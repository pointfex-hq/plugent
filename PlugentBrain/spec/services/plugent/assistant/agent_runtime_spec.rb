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

  it 'binds agentic previews to publication without proposing trusted conversation changes' do
    allow(ENV).to receive(:[]).and_call_original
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

  def scripted_provider(replies)
    recorded = []
    queue = replies.dup
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      recorded << request
      reply = queue.shift
      content = reply
      calls = []
      Plugent::Assistant::ProviderContract::Response.new(
        content: content, tool_calls: calls, finish_reason: calls.empty? ? 'stop' : 'tool_calls',
        usage: { input_tokens: 40, output_tokens: 15, thinking_tokens: 0 },
        provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
      )
    end
    provider.define_singleton_method(:requests) { recorded }
    provider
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

  it 'keeps Agentic previews out of memory proposals and accepted history' do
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
      expect(result).to include(outcome: 'answer', reason_code: 'agentic_model_text', memory_proposal: nil)
      expect(memory.read_snapshot(**scope)).to eq(accepted)
    end
  end

  it 'reuses displayed order only for the same publication and does not accept unverified history' do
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

  it 'withholds an answer if publication changes while the provider is responding' do
    publish_fixture(shop, owner)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    provider = queue_provider do
      Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
        Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: 'Maple', sku: 'MAP', price_mode: 'fixed', price_bdt: 42)
      end
      publish_fixture(shop, owner)
      ['Outdated answer', []]
    end
    result = described_class.new(provider: provider, memory: memory, budget: budget).call(context: context, session_key: session_key, message: 'Maple?')
    expect(result).to include(reason_code: 'stale_evidence', sources: [], memory_proposal: nil)
    expect(result[:reply_text]).not_to include('Outdated answer')
  end
end
