# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::AgentRuntime, type: :model do
  self.use_transactional_tests = false

  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:memory) { Plugent::Assistant::ConversationMemory.new(redis: redis, ttl: 60, max_messages: 12) }
  let(:budget) { Plugent::Assistant::ReplyBudget.new(redis: redis) }
  let(:session_key) { "preview:#{SecureRandom.uuid}" }
  let!(:shop) { create(:account, name: 'Deshi Loom') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }

  before do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::BusinessSetting.create!(
        account_id: shop.id, language: 'bn', tone: 'professional',
        delivery_fee_bdt: 70, instructions: 'Always greet politely and mention COD is available.'
      )
    end
  end

  after do
    memory.clear(account_id: shop.id, session_key: session_key)
    date = Time.current.in_time_zone('Asia/Dhaka').to_date
    redis.del("plugent:reply:spend:#{shop.id}:#{date}")
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueVariant.where(account_id: shop.id).delete_all
      Plugent::CatalogueItem.where(account_id: shop.id).delete_all
      Plugent::KnowledgeEntry.where(account_id: shop.id).delete_all
      Plugent::BusinessSetting.where(account_id: shop.id).delete_all
    end
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  def scripted_output(reply, request)
    if reply.is_a?(Integer)
      args = { 'item_id' => reply }
      tool = contract::ToolCall.new(id: 'details', name: 'get_product_details', arguments: args,
                                    raw_arguments: args.to_json, malformed: false)
      [nil, [tool]]
    elsif reply.is_a?(Symbol)
      claims = JSON.parse(request.messages.last.content).fetch('claims')
      claim = claims.find { |candidate| candidate.fetch('kind') == reply.to_s }
      [{ mode: 'grounded', claims: [claim] }.to_json, []]
    else
      [{ mode: 'direct', text: reply }.to_json, []]
    end
  end

  def scripted_provider(replies)
    recorded = []
    queue = replies.dup
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      recorded << request
      reply = queue.shift
      content, calls = scripted_output(reply, request)
      Plugent::Assistant::ProviderContract::Response.new(
        content: content, tool_calls: calls, finish_reason: calls.empty? ? 'stop' : 'tool_calls',
        usage: { input_tokens: 40, output_tokens: 15, thinking_tokens: 0 },
        provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
      )
    end
    provider.define_singleton_method(:requests) { recorded }
    provider
  end

  it 'injects shop persona with untrusted delimiter and retains multi-turn history across follow-ups and corrections' do
    black, blue = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      ['Black Cotton Panjabi', 'Blue Linen Shirt'].map do |name|
        item = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: name,
                                              price_mode: 'fixed', price_bdt: 1900, stock: 5, custom_fields: { 'material' => 'Cotton' })
        Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item_id: item.id, options: { 'size' => 'L' }, option_signature: 'l',
                                          stock: 2)
        item.id
      end
    end
    provider = scripted_provider([black, :availability, black, :availability, black, :availability,
                                  black, :price, black, :material, blue, :price])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    ['show me a panjabi', 'black', 'L', 'price?', 'material?', 'actually show me a blue shirt instead'].each do |turn|
      result = runtime.call(context: context, session_key: session_key, message: turn)
      expect(result[:outcome]).to eq('answer')
    end

    expect(memory.read(account_id: shop.id, session_key: session_key).last.to_s).to include('Blue Linen Shirt')
    system_prompt = provider.requests.first.messages.first.content
    expect(system_prompt).to include('Deshi Loom', 'Shop tone: professional', 'Shop default language: Bangla')
    expect(system_prompt).to include('<shop_owner_instructions>', 'Always greet politely and mention COD is available.')

    fifth_user_history = provider.requests[8].messages.select { |msg| msg.role == 'user' }.map(&:content)
    expect(fifth_user_history).to eq(['show me a panjabi', 'black', 'L', 'price?', 'material?'])

    sixth_user_history = provider.requests[10].messages.select { |msg| msg.role == 'user' }.map(&:content)
    expect(sixth_user_history.last).to eq('actually show me a blue shirt instead')
    expect(budget.usage(shop.id)[:model_reserved_micro_bdt]).to be > 0
  end

  it 'preserves the selected product when a Bengali material follow-up follows an English price question', :aggregate_failures do
    item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'Fictional Midnight Panjabi',
                                     sku: 'SMK-PNJ-01', price_mode: 'fixed', price_bdt: 1750, custom_fields: { 'material' => '100% Cotton' })
    end
    provider = scripted_provider([item.id, :price, item.id, :material])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    price = runtime.call(context: context, session_key: session_key, message: 'What is the price of SMK-PNJ-01?')
    material = runtime.call(context: context, session_key: session_key, message: 'ওটার কাপড় কী?')

    expect(price).to include(outcome: 'answer', language: 'en', reply_text: include('1750'))
    expect(material).to include(outcome: 'answer', language: 'bn', reply_text: include('100% Cotton'))
    expect(provider.requests[2].messages.first.content).to include("Selected product: item_id=#{item.id}", 'detected: bn')
    expect(provider.requests[2].messages.first.content).to include('read its details by the accepted item ID')
    expect(material[:sources]).to include(hash_including(id: item.id, fields_used: ['material']))
  end

  it 'enforces daily Redis spend caps across agent turns and reflects reservations in ReplyBudget#usage' do
    provider = scripted_provider(['Hello!', 'Should not run'])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    first = runtime.call(context: context, session_key: session_key, message: 'Hi')
    expect(first[:outcome]).to eq('answer')
    reserved = first.dig(:trace, :reserved_micro_bdt)
    expect(reserved).to be > 0
    expect(budget.usage(shop.id)[:model_reserved_micro_bdt]).to eq(reserved)

    with_modified_env(PLUGENT_LLM_DAILY_MICRO_BDT: reserved.to_s) do
      blocked = runtime.call(context: context, session_key: session_key, message: 'Second question')
      expect(blocked).to include(outcome: 'safe_fallback', reason_code: 'shop_quota_exceeded')
    end
    expect(provider.requests.size).to eq(1)
  end

  it 'tracks accepted product and variant context, refreshes prices between turns, clears on switch, and allows direct chat', :aggregate_failures do
    panjabi, black_l, white_l = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      item = Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', status: 'visible', name: 'Festive Panjabi',
        sku: 'PNJ-01', price_mode: 'fixed', price_bdt: 1800, stock: 6
      )
      b_l = Plugent::CatalogueVariant.create!(
        account_id: shop.id, catalogue_item_id: item.id, options: { 'colour' => 'Black', 'size' => 'L' },
        option_signature: 'black-l', price_bdt: 1900, stock: 3
      )
      w_l = Plugent::CatalogueVariant.create!(
        account_id: shop.id, catalogue_item_id: item.id, options: { 'colour' => 'White', 'size' => 'L' },
        option_signature: 'white-l', price_bdt: 1850, stock: 2
      )
      [item, b_l, w_l]
    end
    provider = scripted_provider([panjabi.id, :availability, panjabi.id, :price, panjabi.id, :price,
                                  panjabi.id, :price, 'Bees collect nectar from flowers and store it in honeycomb cells.'])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    first = runtime.call(context: context, session_key: session_key, message: 'Black L ache?', language: 'banglish')
    expect(first[:reply_text]).to include('Black L size', 'stock-e ache')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state].dig('selected_variant', 'id')).to eq(black_l.id)

    second = runtime.call(context: context, session_key: session_key, message: 'dam?', language: 'banglish')
    expect(second[:reply_text]).to include('Black L size', '৳1900.00')

    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { black_l.update!(price_bdt: 2050, revision: 2) }
    third = runtime.call(context: context, session_key: session_key, message: 'dam?', language: 'banglish')
    expect(third[:reply_text]).to include('Black L size', '৳2050.00')

    fourth = runtime.call(context: context, session_key: session_key, message: 'actually the white one in L', language: 'en')
    expect(fourth[:reply_text]).to include('White L size', '৳1850.00')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state].dig('selected_variant', 'id')).to eq(white_l.id)

    fifth = runtime.call(context: context, session_key: session_key, message: 'How do bees make honey?')
    expect(fifth).to include(outcome: 'answer', sources: [])
    expect(fifth.dig(:trace, :tool_calls)).to eq(0)
  end

  it 'blocks stale publication when a product, variant, or policy changes during generation', :aggregate_failures do
    item, policy_entry = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      product = Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', status: 'visible', name: 'Linen Panjabi',
        sku: 'LIN-01', price_mode: 'fixed', price_bdt: 1600, stock: 4
      )
      faq = Plugent::KnowledgeEntry.create!(
        account_id: shop.id, kind: 'policy', title: 'Flash Sale', body: '10% off today only.',
        active: true, private_entry: false, timed_offer: true, expires_at: 1.hour.from_now
      )
      [product, faq]
    end
    step = 0
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      step += 1
      if step == 1
        call = contract::ToolCall.new(id: 'c1', name: 'get_product_details', arguments: { 'item_id' => item.id },
                                      raw_arguments: { item_id: item.id }.to_json, malformed: false)
        contract::Response.new(content: nil, tool_calls: [call], finish_reason: 'tool_calls', usage: {},
                               provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: {})
      elsif step == 2
        Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { item.update!(price_bdt: 2100, revision: 2) }
        claim = JSON.parse(request.messages.last.content).fetch('claims').find { |c| c['kind'] == 'price' }
        contract::Response.new(content: "GROUNDED: #{claim['ref']}", tool_calls: [], finish_reason: 'stop', usage: {},
                               provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: {})
      elsif step == 3
        call = contract::ToolCall.new(id: 'c2', name: 'search_shop_knowledge', arguments: { 'query' => 'Flash Sale' },
                                      raw_arguments: { query: 'Flash Sale' }.to_json, malformed: false)
        contract::Response.new(content: nil, tool_calls: [call], finish_reason: 'tool_calls', usage: {},
                               provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: {})
      else
        Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { policy_entry.update!(expires_at: 1.minute.ago) }
        claim = JSON.parse(request.messages.last.content).fetch('claims').first
        contract::Response.new(content: "GROUNDED: #{claim['ref']}", tool_calls: [], finish_reason: 'stop', usage: {},
                               provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: {})
      end
    end

    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    stale_price = runtime.call(context: context, session_key: session_key, message: 'Price of LIN-01?', language: 'en')
    expect(stale_price).to include(outcome: 'safe_fallback', reason_code: 'stale_evidence', sources: [], memory_proposal: nil)
    expect(stale_price[:reply_text]).not_to include('1600')
    expect(memory.read(account_id: shop.id, session_key: session_key)).to be_empty

    stale_policy = runtime.call(context: context, session_key: session_key, message: 'Is the flash sale active?', language: 'en')
    expect(stale_policy).to include(outcome: 'safe_fallback', reason_code: 'stale_evidence', sources: [], memory_proposal: nil)
    expect(stale_policy[:reply_text]).not_to include('10%')
  end

  it 'returns a safe item clarification without crashing when no candidates exist in a fresh session (F8)', :aggregate_failures do
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |_request, &reserve|
      reserve.call(BigDecimal(300))
      Plugent::Assistant::ProviderContract::Response.new(
        content: 'CLARIFY: item', tool_calls: [], finish_reason: 'stop',
        usage: { input_tokens: 25, output_tokens: 5, thinking_tokens: 0 },
        provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
      )
    end
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    result = runtime.call(context: context, session_key: session_key, message: 'ওটার কাপড় কী?', language: 'bn')
    expect(result).to include(outcome: 'clarify', reason_code: 'clarify_item', sources: [])
    expect(result[:reply_text]).to include('কোন পণ্য')
    expect(result[:memory_proposal]).to include(user_message: nil, assistant_message: nil)
    expect(result.dig(:memory_proposal, :state)).to include('pending_clarification' => 'item')
    expect(result.dig(:memory_proposal, :state)).not_to have_key('candidate_items')
    expect(provider).to have_received(:complete).once
  end
end
