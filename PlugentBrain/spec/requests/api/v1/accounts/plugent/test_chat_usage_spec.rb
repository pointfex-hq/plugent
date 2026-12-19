# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Plugent::TestChatController usage integration', type: :request do
  self.use_transactional_tests = false

  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:memory) { Plugent::Assistant::ConversationMemory.new(redis: redis, ttl: 60, max_messages: 6) }
  let(:session_key) { "preview:#{SecureRandom.uuid}" }
  let!(:shop) { create(:account, name: 'Usage Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }

  before do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::BusinessSetting.create!(account_id: shop.id, language: 'en', tone: 'friendly', delivery_fee_bdt: 60)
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

  it 'reflects real AgentRuntime model spend reservations in GET test_chat/usage' do
    adapter = Plugent::Assistant::Groq.new(model: 'openai/gpt-oss-20b', key: 'synthetic')
    provider = Plugent::Assistant::ProviderRouter.new(providers: [adapter], circuit: Plugent::Assistant::ProviderCircuit.new)
    completion = stub_request(:post, 'https://api.groq.com/openai/v1/chat/completions').to_return(body: {
      choices: [{ finish_reason: 'stop', message: { content: '{"mode":"clarify","question":"location","text":"Which area?"}' } }],
      usage: { prompt_tokens: 45, completion_tokens: 12 }
    }.to_json)

    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    result = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory)
                                             .call(context: context, session_key: session_key, message: 'Delivery fee?')
    reserved = result.dig(:trace, :reserved_micro_bdt)
    expect(reserved).to be > 0
    expect(completion).to have_been_requested.once

    get "/api/v1/accounts/#{shop.id}/plugent/test_chat/usage", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    data = response.parsed_body.fetch('data')
    expect(data.fetch('model_reserved_micro_bdt')).to be_between(1, reserved).inclusive
    expect(data.fetch('model_settled_micro_bdt')).to eq(data.fetch('model_reserved_micro_bdt'))
  end
end
