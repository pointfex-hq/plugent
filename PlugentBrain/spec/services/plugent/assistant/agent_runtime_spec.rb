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
      Plugent::BusinessSetting.where(account_id: shop.id).delete_all
    end
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  def scripted_provider(replies)
    recorded = []
    queue = replies.dup
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      recorded << request
      Plugent::Assistant::ProviderContract::Response.new(
        content: queue.shift, tool_calls: [], finish_reason: 'stop',
        usage: { input_tokens: 40, output_tokens: 15, thinking_tokens: 0 },
        provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
      )
    end
    provider.define_singleton_method(:requests) { recorded }
    provider
  end

  it 'injects shop persona with untrusted delimiter and retains multi-turn history across follow-ups and corrections' do
    provider = scripted_provider([
                                   'We have Black and White Cotton Panjabi. Which colour do you prefer?',
                                   'Black Cotton Panjabi is available in M, L, XL. Which size?',
                                   'Black Cotton Panjabi in size L is in stock.',
                                   'The price for Black Cotton Panjabi (L) is ৳1900.',
                                   'It is made of 100% Cotton.',
                                   'Switched to Blue Linen Shirt — available in M and L for ৳1200.'
                                 ])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    ['show me a panjabi', 'black', 'L', 'price?', 'material?', 'actually show me a blue shirt instead'].each do |turn|
      result = runtime.call(context: context, session_key: session_key, message: turn)
      expect(result[:outcome]).to eq('answer')
    end

    system_prompt = provider.requests.first.messages.first.content
    expect(system_prompt).to include('Deshi Loom', 'Shop tone: professional', 'Shop default language: Bangla')
    expect(system_prompt).to include('<shop_owner_instructions>', 'Always greet politely and mention COD is available.')

    fifth_user_history = provider.requests[4].messages.select { |msg| msg.role == 'user' }.map(&:content)
    expect(fifth_user_history).to eq(['show me a panjabi', 'black', 'L', 'price?', 'material?'])

    sixth_user_history = provider.requests[5].messages.select { |msg| msg.role == 'user' }.map(&:content)
    expect(sixth_user_history.last).to eq('actually show me a blue shirt instead')
    expect(budget.usage(shop.id)[:model_reserved_micro_bdt]).to be > 0
  end

  it 'enforces daily Redis spend caps across agent turns and reflects reservations in ReplyBudget#usage' do
    provider = scripted_provider(['First answer', 'Should not run'])
    runtime = described_class.new(provider: provider, memory: memory, budget: budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)

    first = runtime.call(context: context, session_key: session_key, message: 'Show panjabi')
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
end
