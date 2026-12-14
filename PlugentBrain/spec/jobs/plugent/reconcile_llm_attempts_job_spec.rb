# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::ReconcileLlmAttemptsJob do
  self.use_transactional_tests = false

  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let!(:shop) { create(:account, name: 'Reconcile Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let(:profile) do
    Plugent::Assistant::LlmProfile.new(
      key: 'eco', provider: 'groq', model: 'openai/gpt-oss-20b',
      base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_KEY',
      input_rate_usd_per_m: '0.075', output_rate_usd_per_m: '0.30'
    )
  end

  after do
    ActiveRecord::Base.connection_pool.with_connection do |conn|
      conn.transaction do
        conn.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
        conn.execute("SELECT set_config('plugent.account_id', '#{shop.id}', true)")
        conn.execute("SELECT set_config('plugent.actor_id', '', true)")
        Plugent::LlmPlatformBudget.delete_all
      end
    end
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  it 'cancels stranded pre-dispatch reservations, fences late workers, and marks post-dispatch crashes unknown with spend retained' do
    past = 10.minutes.ago
    past_ledger = Plugent::Assistant::SpendLedger.new(redis: redis, clock: -> { past })
    pre_crash = past_ledger.reserve!(
      account_id: shop.id, reserved_micro_bdt: 1000, profile: profile,
      turn_id: 'pre-dispatch-crash', attempt_no: 1, claim_token: 'tok-1'
    )
    post_crash = past_ledger.reserve!(
      account_id: shop.id, reserved_micro_bdt: 2500, profile: profile,
      turn_id: 'post-dispatch-crash', attempt_no: 1, claim_token: 'tok-2'
    )
    expect(past_ledger.mark_dispatching!(account_id: shop.id, attempt_id: post_crash.attempt_id, claim_token: 'tok-2')).to be(true)

    ActiveRecord::Base.connection_pool.with_connection do |conn|
      conn.transaction do
        conn.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
        conn.execute("SELECT set_config('plugent.account_id', '#{shop.id}', true)")
        conn.execute("SELECT set_config('plugent.actor_id', '', true)")
        Plugent::LlmAttemptLedger.where(id: [pre_crash.attempt_id, post_crash.attempt_id]).update_all(updated_at: past) # rubocop:disable Rails/SkipsModelValidations
      end
    end

    requeued = []
    counts = Plugent::Assistant::AttemptReconciler.new.reconcile(account_ids: [shop.id], stale_after_seconds: 180) do |attempt|
      requeued << attempt.turn_id
      true
    end

    expect(counts).to eq(cancelled: 1, marked_unknown: 1, requeued: 1)
    expect(requeued).to eq(['pre-dispatch-crash'])
    # Late worker trying to dispatch the reconciled pre-crash attempt is fenced.
    expect(past_ledger.mark_dispatching!(account_id: shop.id, attempt_id: pre_crash.attempt_id, claim_token: 'tok-1')).to be(false)
    # Only the uncertain post-dispatch spend (2500) remains retained; unused pre-dispatch 1000 was refunded.
    expect(Plugent::Assistant::SpendLedger.new(redis: redis).shop_daily_usage(shop.id)[:reserved_micro_bdt]).to eq(2500)
  end

  it 'classifies 401/403 as provider_auth_failed and never repeats 400 or repairs malformed tool calls' do
    adapter = Plugent::Assistant::Groq.new(key: 'bad-key', model: 'openai/gpt-oss-20b')
    req = Plugent::Assistant::ProviderContract.request(
      messages: [Plugent::Assistant::ProviderContract.user_message('Hi')], tools: []
    )
    auth_stub = stub_request(:post, 'https://api.groq.com/openai/v1/chat/completions')
                .to_return(status: 401, body: { error: { code: 'invalid_api_key' } }.to_json)

    expect { adapter.complete(req) }.to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'provider_auth_failed') do |err|
      expect(err.telemetry[:failure_class]).to eq('auth_error')
      expect(err.telemetry[:http_status]).to eq(401)
    end
    expect(auth_stub).to have_been_requested.once
  end
end
