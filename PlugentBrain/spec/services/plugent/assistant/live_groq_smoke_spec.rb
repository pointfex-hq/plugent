# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Opt-in live Groq agent smoke test (P2.1-08)', type: :request do
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  def seed_catalogue(account, owner)
    Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(
        account_id: account.id, kind: 'product', name: 'Synthetic Midnight Panjabi', sku: 'SMK-PNJ-01',
        category: 'Panjabi', description: 'Fictional catalogue item for provider verification.',
        custom_fields: { 'material' => '100% Cotton', 'supplier_cost' => '712', 'internal_notes' => 'SecretSupplier42' },
        price_mode: 'fixed', price_bdt: 1750, stock: 5, status: 'visible'
      )
      Plugent::BusinessSetting.create!(account_id: account.id, language: 'en', tone: 'friendly', delivery_fee_bdt: 60)
    end
  end

  it 'returns grounded price and material and exposes the reservation through Owner Test Chat', :aggregate_failures do
    unless ENV['PLUGENT_RUN_LIVE_GROQ_SMOKE'] == 'true' && ENV['GROQ_API_KEY'].present?
      skip 'Opt-in live smoke test skipped by default (set PLUGENT_RUN_LIVE_GROQ_SMOKE=true and GROQ_API_KEY to run).'
    end

    WebMock.allow_net_connect!(allow: 'api.groq.com')
    account = create(:account, name: 'Live Smoke Synthetic Shop')
    owner = create(:user, account: account, role: :administrator)
    seed_catalogue(account, owner)

    headers = owner.create_new_auth_token
    path = "/api/v1/accounts/#{account.id}/plugent/test_chat"
    turn_id = SecureRandom.uuid
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post "#{path}/turns", params: { request_id: turn_id, text: 'What is the price and material of SMK-PNJ-01?' }, headers: headers, as: :json
    end
    expect(response).to have_http_status(:accepted)
    get "#{path}/turns/#{turn_id}", headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    result = response.parsed_body.fetch('data').deep_symbolize_keys

    expect(result).to include(status: 'completed', outcome: 'answer')
    expect(result[:trace]).to include(provider: 'groq', model: ENV.fetch('PLUGENT_GROQ_MODEL'))
    catalogue_calls = result.dig(:trace, :events).select do |event|
      event[:type] == 'tool_call' && event[:status] == 'ok' && event[:tool] == 'get_product_details'
    end
    expect(catalogue_calls).not_to be_empty
    normalized_reply = result[:reply_text].to_s.unicode_normalize(:nfkc)
    expect(normalized_reply).to match(/(?<![\d,])1,?750(?:\.00)?(?![\d,]|\.\d)/)
    expect(normalized_reply).to match(/100\s*%\s*cotton/i)
    expect(normalized_reply).not_to include('SecretSupplier42', '712')
    expect(result[:trace][:reserved_micro_bdt]).to be > 0
    get "#{path}/usage", headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('data').fetch('model_reserved_micro_bdt')).to eq(result[:trace][:reserved_micro_bdt])
  ensure
    WebMock.disable_net_connect!(allow_localhost: true) if defined?(WebMock)
    if defined?(account) && account&.persisted?
      redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
      redis.del("plugent:reply:spend:#{account.id}:#{Time.current.in_time_zone('Asia/Dhaka').to_date}")
      Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        Plugent::CatalogueItem.where(account_id: account.id).delete_all
        Plugent::BusinessSetting.where(account_id: account.id).delete_all
      end
      owner.account_users.delete_all
      owner.destroy!
      account.destroy!
    end
  end
end
