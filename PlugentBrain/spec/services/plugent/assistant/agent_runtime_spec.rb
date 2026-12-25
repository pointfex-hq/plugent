# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::Assistant::AgentRuntime, type: :model do
  include PlugentPublication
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
      Plugent::KnowledgeEntry.where(account_id: shop.id).delete_all
      Plugent::CatalogueVariant.where(account_id: shop.id).delete_all
      Plugent::CatalogueItem.where(account_id: shop.id).delete_all
      Plugent::BusinessSetting.where(account_id: shop.id).delete_all
    end
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  # The per-turn system block sits just before the buyer message (see PromptBuilder).
  it 'binds agentic previews to publication without proposing trusted conversation changes' do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('PLUGENT_REPLY_MODE').and_return('agentic')
    expect(Plugent::Assistant::Agent::SafetyPolicy).not_to receive(:check)
    expect(Plugent::Assistant::PreviewInput.prepare('I have a complaint')).to eq(text: 'I have a complaint')
    expect(Plugent::Assistant::PreviewInput.prepare('OTP 123456')[:minimized]).to be(true)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    before = memory.read_snapshot(account_id: shop.id, session_key: session_key, policy_revision: nil)
    runtime = described_class.new(provider: scripted_provider(['hello']), memory: memory, budget: budget)
    result = runtime.call(context: context, session_key: session_key, message: 'hello')
    expect(result[:reason_code]).to eq('agentic_model_text')
    expect(result[:evidence_dependencies]).to include(include(kind: 'publication_version'))
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key, policy_revision: nil)).to eq(before)
  end

  def turn_prompt(request)
    request.messages.reverse.find { |message| message.role == 'system' }.content
  end

  def scripted_output(reply, request)
    if reply.is_a?(Integer)
      args = { 'item_id' => reply }
      tool = contract::ToolCall.new(id: 'details', name: 'get_product_details', arguments: args,
                                    raw_arguments: args.to_json, malformed: false)
      [nil, [tool]]
    elsif reply == :search
      args = { 'query' => 'Indigo' }
      [nil, [contract::ToolCall.new('search', 'search_catalogue', args, args.to_json, false)]]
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
      if reply.is_a?(Integer) && queue.first.is_a?(Symbol) && request.messages.last.role == 'tool' &&
         JSON.parse(request.messages.last.content).dig('data', 'item', 'id') == reply
        reply = queue.shift
      end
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

  it 'injects shop persona with untrusted delimiter and retains multi-turn history across follow-ups and corrections', :aggregate_failures do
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
    publish_fixture(shop, owner)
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
    before_current_reads = provider.requests[8].messages.take_while { |message| message.role != 'tool' }
    expect(before_current_reads.select { |message| message.role == 'assistant' }).to all(have_attributes(content: nil))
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
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    price = runtime.call(context: context, session_key: session_key, message: 'What is the price of SMK-PNJ-01?')
    material = runtime.call(context: context, session_key: session_key, message: 'ওটার কাপড় কী?')

    expect(price).to include(outcome: 'answer', language: 'en', reply_text: include('1750'))
    expect(material).to include(outcome: 'answer', language: 'bn', reply_text: include('100% Cotton'))
    follow_up = provider.requests.find { |request| request.messages.any? { |message| message.content == 'ওটার কাপড় কী?' } }
    expect(turn_prompt(follow_up)).to include("Selected product: item_id=#{item.id}", 'detected: bn')
    expect(turn_prompt(follow_up)).to include('read its details by the accepted item ID')
    expect(material[:sources]).to include(hash_including(id: item.id, fields_used: ['material']))
  end

  it 'enforces daily Redis spend caps across agent turns and reflects reservations in ReplyBudget#usage' do
    provider = scripted_provider(['Hello!', 'Should not run'])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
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
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    first = runtime.call(context: context, session_key: session_key, message: 'Black L ache?', language: 'banglish')
    expect(first[:reply_text]).to include('Black L size', 'stock-e ache')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state].dig('selected_variant', 'id')).to eq(black_l.id)

    second = runtime.call(context: context, session_key: session_key, message: 'dam?', language: 'banglish')
    expect(second[:reply_text]).to include('Black L size', '৳1900.00')

    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { black_l.update!(price_bdt: 2050, revision: 2) }
    publish_fixture(shop, owner)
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
    publish_fixture(shop, owner)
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
        content: '{"mode":"clarify","question":"item","text":"কোন পণ্য সম্পর্কে জানতে চান?"}', tool_calls: [], finish_reason: 'stop',
        usage: { input_tokens: 25, output_tokens: 5, thinking_tokens: 0 },
        provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
      )
    end
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    result = runtime.call(context: context, session_key: session_key, message: 'ওটার কাপড় কী?', language: 'bn')
    expect(result).to include(outcome: 'clarify', reason_code: 'clarify_item', sources: [])
    expect(result[:reply_text]).to include('কোন পণ্য')
    expect(result[:memory_proposal]).to include(user_message: nil, assistant_message: nil)
    expect(result.dig(:memory_proposal, :state)).to include('pending_clarification' => 'item')
    expect(result.dig(:memory_proposal, :state)).not_to have_key('candidate_items')
    expect(provider).to have_received(:complete).once
  end

  def build_nila_catalogue(target_shop, target_owner)
    Plugent::ShopContext.with(account_id: target_shop.id, actor: target_owner, write: true) do
      Plugent::BusinessSetting.find_or_create_by!(account_id: target_shop.id).update!(
        language: 'bn', tone: 'professional', delivery_fee_bdt: 120, instructions: 'COD available.'
      )
      item = Plugent::CatalogueItem.create!(
        account_id: target_shop.id, kind: 'product', status: 'visible', name: 'Nila Cotton Shirt',
        sku: 'NILA-01', price_mode: 'fixed', price_bdt: 1450, stock: 8, custom_fields: { 'material' => '100% Cotton' }
      )
      l_var = Plugent::CatalogueVariant.create!(
        account_id: target_shop.id, catalogue_item_id: item.id,
        options: { 'colour' => 'Black', 'size' => 'L' }, option_signature: 'black-l', price_bdt: 1450, stock: 4
      )
      xl_var = Plugent::CatalogueVariant.create!(
        account_id: target_shop.id, catalogue_item_id: item.id,
        options: { 'colour' => 'Black', 'size' => 'XL' }, option_signature: 'black-xl', price_bdt: 1550, stock: 4
      )
      [item, l_var, xl_var]
    end
  end

  def queue_provider
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      content, calls = yield(request)
      contract::Response.new(content: content, tool_calls: Array(calls), finish_reason: Array(calls).any? ? 'tool_calls' : 'stop',
                             usage: { input_tokens: 20, output_tokens: 10, thinking_tokens: 0 },
                             provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 })
    end
    provider
  end

  { 'agentic' => 'agentic_model_text', 'rag' => 'rag_model_text', 'agent' => 'unverified_model_text' }.each do |mode, reason|
    it "keeps #{reason} out of both memory proposals and accepted history", :aggregate_failures do
      allow(Plugent::Assistant::PreviewMode).to receive(:engine).and_return(mode)
      allow(Plugent::Assistant::Agent::TerminalPlan).to receive(:relaxed?).and_return(mode == 'agent')
      provider = queue_provider { ['The price is 999 taka.', []] }
      runtime = described_class.new(provider: provider, memory: memory, budget: budget)
      publish_fixture(shop, owner)
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      scope = { account_id: shop.id, session_key: session_key }
      cart = [{ 'item_id' => 1, 'quantity' => 2 }]
      memory.commit_proposal(**scope, expected_version: 0,
                             proposal: { state: { 'cart' => cart }, user_message: 'Two shirts', assistant_message: 'Two selected.' })
      accepted = memory.read_snapshot(**scope)
      expect(accepted[:state]['cart']).to eq(cart)

      [false, true].each do |persist|
        result = runtime.call(context: context, session_key: session_key, message: 'What is the price?', persist: persist)
        expect(result).to include(outcome: 'answer', reason_code: reason, memory_proposal: nil)
        expect(memory.read_snapshot(**scope)).to eq(accepted)
      end
    end
  end

  def quote_tool_call(id, lines, location: 'Sylhet')
    args = { 'lines' => lines, 'location' => location }
    contract::ToolCall.new(id: id, name: 'calculate_quote', arguments: args, raw_arguments: args.to_json, malformed: false)
  end

  def details_tool_call(id, item_id)
    args = { 'item_id' => item_id }
    contract::ToolCall.new(id: id, name: 'get_product_details', arguments: args, raw_arguments: args.to_json, malformed: false)
  end

  it 'establishes fresh quote-only XL selection, strips internal_meta, and keeps continuity over prior L (F3)', :aggregate_failures do
    nila, l_var, xl_var = build_nila_catalogue(shop, owner)
    step = 0
    provider = queue_provider do |req|
      step += 1
      if step == 1
        [nil, [quote_tool_call('q1', [{ 'item_id' => nila.id, 'variant_id' => xl_var.id, 'quantity' => 1 }])]]
      elsif step == 2
        expect(req.messages.last.content).not_to include('internal_meta')
        ref = JSON.parse(req.messages.last.content).fetch('claims').sole.fetch('ref')
        ["SUMMARY: #{ref} | delivery_eta", []]
      elsif req.messages.last.role == 'tool' && JSON.parse(req.messages.last.content)['claims']
        expect(turn_prompt(req)).to include("Selected variant: variant_id=#{xl_var.id}")
        claims = JSON.parse(req.messages.last.content).fetch('claims')
        ["GROUNDED: #{claims.find { |claim| claim['kind'] == 'material' }.fetch('ref')}", []]
      elsif step == 3 || step == 4
        expect(turn_prompt(req)).to include("Selected variant: variant_id=#{xl_var.id}")
        [nil, [details_tool_call("d#{step}", l_var.catalogue_item_id)]]
      else
        raise 'missing detail evidence'
      end
    end
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    fresh = runtime.call(context: context, session_key: session_key, message: '1 Black XL NILA-01 Sylhet total?', language: 'en')
    expect(fresh[:reply_text]).to include('1670.00', 'I can’t confirm the delivery date.')
    saved = memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state]
    expect(saved.dig('selected_item', 'id')).to eq(nila.id)
    expect(saved.dig('selected_variant', 'id')).to eq(xl_var.id)

    material = runtime.call(context: context, session_key: session_key, message: 'ওটার কাপড় কী?')
    expect(material[:reply_text]).to include('100% Cotton')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state].dig('selected_variant', 'id')).to eq(xl_var.id)

    switched = runtime.call(context: context, session_key: session_key, message: 'English please')
    expect(switched).to include(outcome: 'answer', language: 'en')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state].dig('selected_variant', 'id')).to eq(xl_var.id)
  end

  it 'replaces L with quote-only XL, isolates unused quotes, clears multi-item quotes, and isolates shared SKUs (F3)', :aggregate_failures do
    nila, l_var, xl_var = build_nila_catalogue(shop, owner)
    second = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible',
                                     name: 'Megh Shirt', sku: 'MEGH-02', price_mode: 'fixed', price_bdt: 900, stock: 5)
    end
    memory.commit_proposal(
      account_id: shop.id, session_key: session_key, expected_version: 0,
      proposal: { user_message: 'Black L', assistant_message: 'L ok',
                  state: { 'selected_item' => { 'id' => nila.id, 'name' => nila.name, 'sku' => 'NILA-01' },
                           'selected_variant' => { 'id' => l_var.id, 'item_id' => nila.id,
                                                   'options' => { 'colour' => 'Black', 'size' => 'L' } } } }
    )
    step = 0
    provider = queue_provider do |req|
      step += 1
      if [1].include?(step)
        [nil, [quote_tool_call('q_l', [{ 'item_id' => nila.id, 'variant_id' => l_var.id, 'quantity' => 1 }]),
               quote_tool_call('q_xl', [{ 'item_id' => nila.id, 'variant_id' => xl_var.id, 'quantity' => 1 }])]]
      elsif step == 3
        [nil, [quote_tool_call('q_m', [{ 'item_id' => nila.id, 'variant_id' => xl_var.id, 'quantity' => 1 },
                                       { 'item_id' => second.id, 'quantity' => 1 }])]]
      else
        ref = JSON.parse(req.messages.last.content).fetch('claims').sole.fetch('ref')
        ["GROUNDED: #{ref}", []]
      end
    end
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    corrected = runtime.call(context: context, session_key: session_key, message: 'na 1 Black XL Sylhet', language: 'banglish')
    expect(corrected[:reply_text]).to include('1670.00')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state].dig('selected_variant', 'id')).to eq(xl_var.id)

    multi = runtime.call(context: context, session_key: session_key, message: 'Quote 1 Black XL NILA-01 and 1 MEGH-02 to Sylhet', language: 'en')
    expect(multi[:outcome]).to eq('answer')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state]).not_to have_key('selected_item')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key)[:state]).not_to have_key('selected_variant')
  end

  it 'refreshes XL price and stock on follow-up, resets on expiry, and isolates shared SKU shops (F3)', :aggregate_failures do
    nila, _l_var, xl_var = build_nila_catalogue(shop, owner)
    other_shop = create(:account, name: 'Other Loom')
    other_owner = create(:user, account: other_shop, role: :administrator)
    other_nila, = build_nila_catalogue(other_shop, other_owner)
    memory.commit_proposal(
      account_id: shop.id, session_key: session_key, expected_version: 0,
      proposal: { user_message: 'XL', assistant_message: '1550',
                  state: { 'selected_item' => { 'id' => nila.id, 'name' => nila.name, 'sku' => 'NILA-01' },
                           'selected_variant' => { 'id' => xl_var.id, 'item_id' => nila.id,
                                                   'options' => { 'colour' => 'Black', 'size' => 'XL' } } } }
    )
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { xl_var.update!(price_bdt: 1650, stock: 0, revision: 2) }
    step = 0
    provider = queue_provider do |req|
      step += 1
      if step == 1
        [nil, [details_tool_call('d1', nila.id)]]
      elsif step == 2
        refs = JSON.parse(req.messages.last.content).fetch('claims').select { |c| c['id'] == xl_var.id && c['item_id'] == nila.id }.pluck('ref')
        ["GROUNDED: #{refs.join(', ')}", []]
      elsif step == 3
        expect(turn_prompt(req)).not_to include('Selected product')
        ['{"mode":"clarify","question":"item","text":"কোন পণ্য সম্পর্কে জানতে চান?"}', []]
      else
        [nil, [quote_tool_call('q_cross', [{ 'item_id' => other_nila.id, 'quantity' => 1 }])]]
      end
    end
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    updated = runtime.call(context: context, session_key: session_key, message: 'dam ar stock?', language: 'banglish')
    expect(updated[:reply_text]).to include('Black XL', '1650', 'stock-e nei')
    expect(updated[:reply_text]).not_to include('1450', '1550')

    memory.clear(account_id: shop.id, session_key: session_key)
    expired = runtime.call(context: context, session_key: session_key, message: 'dam koto?', language: 'banglish')
    expect(expired).to include(outcome: 'clarify', reason_code: 'clarify_item')

    cross = runtime.call(context: context, session_key: session_key, message: 'Quote NILA-01', language: 'en')
    expect(cross).to include(outcome: 'safe_fallback', reason_code: 'budget_exhausted')
  ensure
    if other_shop
      Plugent::ShopContext.with(account_id: other_shop.id, actor: other_owner, write: true) do
        Plugent::CatalogueVariant.where(account_id: other_shop.id).delete_all
        Plugent::CatalogueItem.where(account_id: other_shop.id).delete_all
        Plugent::BusinessSetting.where(account_id: other_shop.id).delete_all
      end
      other_owner&.account_users&.delete_all
      other_owner&.destroy!
      other_shop.destroy!
    end
  end

  it 'blocks stale quote total when a qualifying delivery policy is published before final acceptance (F2)', :aggregate_failures do
    nila, _l_var, xl_var = build_nila_catalogue(shop, owner)
    other_item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'Other',
                                     sku: 'OTH-02', price_mode: 'fixed', price_bdt: 500, stock: 5)
    end
    step = 0
    provider = queue_provider do |req|
      step += 1
      if [1, 3].include?(step)
        [nil, [quote_tool_call("q#{step}", [{ 'item_id' => nila.id, 'variant_id' => xl_var.id, 'quantity' => 2 }])]]
      elsif step == 2
        Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
          Plugent::KnowledgeEntry.create!(account_id: shop.id, kind: 'delivery', title: 'Free over 2 XL',
                                          body: 'Order 2+ Nila XL for free delivery.', active: true, private_entry: false,
                                          catalogue_item: nila)
        end
        ref = JSON.parse(req.messages.last.content).fetch('claims').sole.fetch('ref')
        ["GROUNDED: #{ref}", []]
      else
        ref = JSON.parse(req.messages.last.content).fetch('claims').sole.fetch('ref')
        ["GROUNDED: #{ref}", []]
      end
    end
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    stale = runtime.call(context: context, session_key: session_key, message: '2 Black XL NILA-01 to Sylhet total?', language: 'en')
    expect(stale).to include(outcome: 'safe_fallback', reason_code: 'stale_evidence', memory_proposal: nil)
    expect(stale[:reply_text]).not_to include('3220')

    relinked_note = Plugent::ShopContext.with(account_id: shop.id, actor: owner) { Plugent::KnowledgeEntry.where(account_id: shop.id).last }
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { relinked_note.update!(catalogue_item: other_item) }
    accepted = runtime.call(context: context, session_key: session_key, message: '2 Black XL NILA-01 to Sylhet total?', language: 'en')
    expect(accepted[:reply_text]).to include('3100.00', '120.00', '3220.00')
  end

  it 'recovers a unique subtotal and material from fresh reads after premature responses' do
    item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'রাইস বক্স', sku: 'RICE-01',
                                     price_mode: 'fixed', price_bdt: 350, stock: 4, custom_fields: { 'material' => 'Paper' })
    end
    step = 0
    provider = queue_provider do |_request|
      step += 1
      case step
      when 1
        [nil, [quote_tool_call('q1', [{ 'item_id' => item.id, 'quantity' => 2 }])]]
      else
        ['unverified cotton', []]
      end
    end
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    quote = runtime.call(context: context, session_key: session_key, message: '২টা RICE-01 Sylhet মোট কত? বাদাম আছে?')
    expect(quote[:reply_text]).to include('700', 'অ্যালার্জি')
    answer = runtime.call(context: context, session_key: session_key, message: 'ওটার কাপড় কী?')
    expect(answer[:reply_text]).to include('Paper')
  end

  it 'does not infer an item or location from ambiguous requests' do
    recovery = Plugent::Assistant::Agent::EvidenceRecovery
    ['না XL Sylhet Dhaka e kal pabo?', 'ওটার কাপড় কী?', '২টা ডেলিভারিসহ কত?'].each do |message|
      expect(recovery.new(message, nil).clarification_ref { raise 'unexpected tool' }).to be_nil
    end
  end

  it 'rechecks the corrected size and fee before reporting delivery uncertainty' do
    item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'Blue Shirt',
                                     price_mode: 'fixed', price_bdt: 850, stock: 4)
    end
    provider = scripted_provider([item.id, :price, item.id, :price])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    runtime.call(context: context, session_key: session_key, message: 'Blue Shirt price?')
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item: item, options: { 'size' => 'XL' }, stock: 3, price_bdt: 950)
    end
    publish_fixture(shop, owner)
    result = runtime.call(context: context, session_key: session_key, message: 'na XL er dam koto? Sylhet e kal pabo?')
    expect(result[:reply_text]).to include('950')
    expect(result[:missing_topics]).to include('delivery_eta')
  end

  it 'finishes a uniquely matched size price without a third provider call' do
    item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      row = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'Indigo Shirt',
                                           price_mode: 'fixed', price_bdt: 850, stock: 4)
      Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item: row, options: { 'size' => 'L' }, stock: 3, price_bdt: 950)
      row
    end
    provider = scripted_provider([:search, item.id, 'no third call'])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    result = runtime.call(context: context, session_key: session_key, message: 'Indigo Shirt L er dam?')
    expect(result[:reply_text]).to include('950')
    expect(provider.requests.length).to eq(2)
  end

  it 'resolves explicit SKU prices through fresh details even if the model only searches' do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'Indigo Shirt',
                                     sku: 'COLOR-10', price_mode: 'fixed', price_bdt: 950, stock: 4)
    end
    provider = scripted_provider([:search, 'wrong'])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    result = runtime.call(context: context, session_key: session_key, message: 'Price of COLOR-10?')
    expect(result[:reply_text]).to include('950')
    expect(provider.requests.length).to eq(2)
    expect(result.dig(:trace, :tool_calls)).to eq(2)
  end
  it 'reuses displayed order only for the same publication and does not accept unverified history' do
    allow(Plugent::Assistant::PreviewMode).to receive(:engine).and_return('agentic')
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    version = Plugent::Assistant::ShopPersona.load(context).publication_version
    provider = scripted_provider(['hello', 'hello'])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    [version, version + 1].each do |revision|
      result = runtime.call(context: context, session_key: session_key, message: 'দ্বিতীয়টি?',
                            previous_preview: { version: revision, text: 'Opal before Jade' })
      expect(result).to include(reason_code: 'agentic_model_text', sources: [], memory_proposal: nil)
    end
    replies = provider.requests.map { |request| request.messages.select { |item| item.role == 'assistant' }.map(&:content) }
    expect(replies).to eq([['Opal before Jade'], []])
  end


  it 'carries real Owner preview corrections through the job without changing accepted state' do
    allow(Plugent::Assistant::PreviewMode).to receive(:engine).and_return('agentic')
    publish_fixture(shop, owner)
    provider = scripted_provider(['Cedar or birch?', 'Birch selected for discussion', 'Checking both'])
    allow(Plugent::Assistant::ProviderRouter).to receive(:for_agent).and_return(provider)
    store = Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id)
    token = nil
    revision = Plugent::Assistant::PreviewPolicy.load(account_id: shop.id, actor: owner).revision
    ['Cedar with a round rim', 'বরং birch, একই আকার', 'Compare both in English'].each do |message|
      turn = store.create(request_id: SecureRandom.uuid, text: message, preview_session_id: token, policy_revision: revision) do |id, server_id|
        Plugent::PreviewTurnJob.perform_now(shop.id, owner.id, id, server_id)
      end
      token = turn.fetch(:preview_session_id)
      displayed = store.show(turn.fetch(:turn_id))
      expect(displayed[:reason_code]).to eq('agentic_model_text')
      expect(displayed.keys & %i[preview_text previous_id]).to be_empty
      key = "preview:#{store.send(:read, turn[:turn_id])[:session_key]}"
      expect(redis.exists?(memory.history_key(shop.id, key))).to be(false)
      expect(redis.exists?(memory.context_key(shop.id, key))).to be(false)
    end
    conversation = provider.requests.last.messages.reject { |m| m.role == 'system' }
    expect(conversation.map(&:role)).to eq(%w[user assistant user assistant user])
    expect(conversation.map(&:content)).to match(['Cedar with a round rim', include('Cedar or birch?'), 'বরং birch, একই আকার',
                                                  include('Birch selected'), 'Compare both in English'])
  end

  it 'resolves a published numeric SKU locally but never forwards the buyer digit span' do
    allow(Plugent::Assistant::PreviewMode).to receive(:engine).and_return('agentic')
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'Cobalt reed',
                                     sku: '1234567890123', price_mode: 'fixed', price_bdt: 90)
    end
    publish_fixture(shop, owner)
    store = Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id)
    ['1234567890123', '1234567890124'].each_with_index do |sku, index|
      id = SecureRandom.uuid
      store.create(request_id: id, text: "Details? #{sku}", preview_session_id: nil)
      text = store.claim(id)[:text]
      expect(text).not_to include(sku)
      expect(text).to include(index.zero? ? 'Cobalt reed' : '[omitted]')
    end
  end

end
