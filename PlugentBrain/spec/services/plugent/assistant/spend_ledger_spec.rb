# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::SpendLedger do
  self.use_transactional_tests = false

  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let!(:shop_a) { create(:account, name: 'Spend Ledger Shop A') }
  let!(:owner_a) { create(:user, account: shop_a, role: :administrator) }
  let!(:shop_b) { create(:account, name: 'Spend Ledger Shop B') }
  let!(:owner_b) { create(:user, account: shop_b, role: :administrator) }
  let(:profile) do
    Plugent::Assistant::LlmProfile.new(
      key: 'economy', provider: 'groq', model: 'openai/gpt-oss-20b',
      base_url: 'https://api.groq.com/openai/v1', credential_alias: 'PLUGENT_GROQ_API_KEY',
      input_rate_usd_per_m: '0.075', output_rate_usd_per_m: '0.30'
    )
  end

  before do
    clean_platform_budgets
  end

  after do
    clean_platform_budgets
    [owner_a, owner_b].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    [shop_a, shop_b].each(&:destroy!)
  end

  def clean_platform_budgets
    ActiveRecord::Base.connection_pool.with_connection do |conn|
      conn.transaction do
        conn.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
        conn.execute("SELECT set_config('plugent.account_id', '#{shop_a.id}', true)")
        conn.execute("SELECT set_config('plugent.actor_id', '', true)")
        Plugent::LlmPlatformBudget.delete_all
      end
    end
  end

  def with_env(overrides)
    previous = overrides.keys.index_with { |k| ENV.fetch(k, nil) }
    overrides.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end

  it 'reserves with the configured conversion rate and rejects invalid prices' do
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
    budget = Plugent::Assistant::ReplyBudget.new(redis: redis)
    guard = Plugent::Assistant::Agent::BudgetGuard.new(budget: budget, rate_limiter: nil)
    trace = Plugent::Assistant::Agent::TurnTrace.new(started: 0, timeout_seconds: 1, initial_model: 'fixture', clock: -> { 0 })
    with_env('PLUGENT_USD_TO_BDT_RATE' => '140.5') do
      trace.next_round!
      attempt = guard.reserve(context: context, microusd: 1, trace: trace, meta: { profile: profile })
      expect(attempt.reserved_micro_bdt).to eq(141)
    end
    with_env('PLUGENT_USD_TO_BDT_RATE' => '0') do
      expect { guard.reserve(context: context, microusd: 1, trace: trace) }
        .to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured')
    end
  end

  it 'keeps the legacy debit if the first PostgreSQL reservation rolls back' do
    date = Time.current.in_time_zone('Asia/Dhaka').to_date
    key = "plugent:reply:spend:#{shop_a.id}:#{date.iso8601}"
    redis.set(key, '800')
    ledger = described_class.new(redis: redis)
    with_env('PLUGENT_LLM_DAILY_MICRO_BDT' => '1000') do
      expect do
        ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 500, profile: profile, turn_id: 'over-cap')
      end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'shop_quota_exceeded')
      expect(redis.get(key)).to eq('800')
    end
  ensure
    redis.del(key)
  end

  it 'stores the fingerprint of the dispatched profile including its endpoint and revision' do
    budget = Plugent::Assistant::ReplyBudget.new(redis: redis)
    meta = { profile_key: profile.key, profile_fingerprint: profile.fingerprint, rates: profile.rates,
             provider: profile.provider, model: profile.model }
    reservation = budget.reserve_attempt(account_id: shop_a.id, micro_bdt: 500, turn_id: 'fingerprint', meta: meta)
    Account.transaction do
      Account.connection.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
      Account.connection.execute("SELECT set_config('plugent.account_id', '#{shop_a.id}', true)")
      expect(Plugent::LlmAttemptLedger.find(reservation.attempt_id).profile_fingerprint).to eq(profile.fingerprint)
    end
  end

  it 'prevents overspending the last budget slot across concurrent threads' do
    with_env('PLUGENT_LLM_DAILY_MICRO_BDT' => '1000', 'PLUGENT_PLATFORM_DAILY_MICRO_BDT' => '5000') do
      ledger = described_class.new(redis: redis)
      barrier = Queue.new
      results = Queue.new

      threads = Array.new(2) do |idx|
        Thread.new do
          barrier.pop
          res = ledger.reserve!(
            account_id: shop_a.id, reserved_micro_bdt: 600, profile: profile,
            turn_id: "concurrent-turn-#{idx}", attempt_no: 1
          )
          results << [:ok, res.attempt_id]
        rescue Plugent::Assistant::ReplyBudget::Rejected => e
          results << [:rejected, e.message]
        end
      end

      2.times { barrier << :go }
      threads.each(&:join)

      outcomes = Array.new(2) { results.pop }
      expect(outcomes.count { |status, _| status == :ok }).to eq(1)
      expect(outcomes.count { |status, code| status == :rejected && code == 'shop_quota_exceeded' }).to eq(1)
      expect(ledger.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(600)
    end
  end

  it 'enforces platform daily caps across multiple shops' do
    with_env('PLUGENT_LLM_DAILY_MICRO_BDT' => '5000', 'PLUGENT_PLATFORM_DAILY_MICRO_BDT' => '1000') do
      ledger = described_class.new(redis: redis)
      ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 700, profile: profile, turn_id: 'plat-1', attempt_no: 1)

      expect do
        ledger.reserve!(account_id: shop_b.id, reserved_micro_bdt: 400, profile: profile, turn_id: 'plat-2', attempt_no: 1)
      end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'platform_quota_exceeded')
    end
  end

  it 'rolls over daily and monthly windows cleanly across Asia/Dhaka boundaries' do
    with_env('PLUGENT_LLM_DAILY_MICRO_BDT' => '1000', 'PLUGENT_LLM_MONTHLY_MICRO_BDT' => '1500') do
      before_midnight = Time.use_zone('Asia/Dhaka') { Time.zone.parse('2026-06-30 23:59:50') }
      after_midnight = Time.use_zone('Asia/Dhaka') { Time.zone.parse('2026-07-01 00:00:10') }

      day1 = described_class.new(redis: redis, clock: -> { before_midnight })
      res1 = day1.reserve!(account_id: shop_a.id, reserved_micro_bdt: 900, profile: profile, turn_id: 'roll-1', attempt_no: 1)
      expect(res1.period_date).to eq(Date.new(2026, 6, 30))
      expect(res1.period_month).to eq('2026-06')

      day2 = described_class.new(redis: redis, clock: -> { after_midnight })
      res2 = day2.reserve!(account_id: shop_a.id, reserved_micro_bdt: 900, profile: profile, turn_id: 'roll-2', attempt_no: 1)
      expect(res2.period_date).to eq(Date.new(2026, 7, 1))
      expect(res2.period_month).to eq('2026-07')
      expect(day2.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(900)
    end
  end

  it 'rejects missing model rates before reservation and settles idempotently' do
    unpriced = Plugent::Assistant::LlmProfile.new(key: 'unpriced', provider: 'groq', model: 'custom/no-rate')
    ledger = described_class.new(redis: redis)

    expect do
      ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 500, profile: unpriced, turn_id: 't-unpriced', attempt_no: 1)
    end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured')

    res = ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 5000, profile: profile, turn_id: 't-settle', attempt_no: 1)
    settled = ledger.settle!(account_id: shop_a.id, attempt_id: res.attempt_id, usage: { input_tokens: 100, output_tokens: 50 }, http_status: 200)
    expected_cost = (((BigDecimal('0.075') * 100) + (BigDecimal('0.30') * 50)) * 125).ceil
    expect(settled.state).to eq('settled')
    expect(settled.settled_micro_bdt).to eq(expected_cost)

    # Duplicate settlement must be idempotent.
    ledger.settle!(account_id: shop_a.id, attempt_id: res.attempt_id, usage: { input_tokens: 999, output_tokens: 999 }, http_status: 200)
    expect(ledger.shop_daily_usage(shop_a.id)).to include(reserved_micro_bdt: expected_cost, settled_micro_bdt: expected_cost)
  end

  it 'retains unknown spend conservatively and refunds only reserved attempts before dispatch' do
    ledger = described_class.new(redis: redis)

    unknown_res = ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 2000, profile: profile, turn_id: 't-unknown', attempt_no: 1)
    unknown = ledger.settle!(account_id: shop_a.id, attempt_id: unknown_res.attempt_id, usage: nil, http_status: 503, failure_class: 'upstream_5xx')
    expect(unknown.state).to eq('unknown')
    expect(ledger.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(2000)

    cancel_res = ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 750, profile: profile, turn_id: 't-cancel', attempt_no: 1)
    expect(ledger.cancel_before_dispatch!(account_id: shop_a.id, attempt_id: cancel_res.attempt_id)).to be(true)
    expect(ledger.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(2000)

    disp_res = ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 300, profile: profile, turn_id: 't-disp', attempt_no: 1, claim_token: 'c1')
    expect(ledger.mark_dispatching!(account_id: shop_a.id, attempt_id: disp_res.attempt_id, claim_token: 'c1')).to be(true)
    expect(ledger.cancel_before_dispatch!(account_id: shop_a.id, attempt_id: disp_res.attempt_id)).to be(false)
  end

  it 'survives Redis reset and carries over legacy Redis daily spend exactly once without double-debit' do
    date = Time.current.in_time_zone('Asia/Dhaka').to_date
    legacy_key = "plugent:reply:spend:#{shop_a.id}:#{date.iso8601}"
    redis.set(legacy_key, '1200')

    ledger = described_class.new(redis: redis)
    expect(ledger.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(1200)

    ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 500, profile: profile, turn_id: 'cutover-1', attempt_no: 1)
    expect(redis.get(legacy_key)).to be_nil
    expect(ledger.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(1700)

    # Re-seeding legacy Redis key or wiping Redis cannot double-debit or erase PostgreSQL spend.
    redis.set(legacy_key, '1200')
    ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 300, profile: profile, turn_id: 'cutover-2', attempt_no: 1)
    expect(ledger.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(2000)

    redis.del(legacy_key)
    budget = Plugent::Assistant::ReplyBudget.new(redis: redis, ledger: ledger)
    expect(budget.usage(shop_a.id)[:model_reserved_micro_bdt]).to eq(2000)
  end

  it 'enforces PostgreSQL RLS across two shops and denies owner access to platform budgets under a restricted role' do
    role = 'plugent_spend_rls_test_role'
    conn = ActiveRecord::Base.connection
    conn.execute("DROP OWNED BY #{role}") if conn.select_value("SELECT 1 FROM pg_roles WHERE rolname = '#{role}'")
    conn.execute("DROP ROLE IF EXISTS #{role}")
    conn.execute("CREATE ROLE #{role} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
    conn.execute("GRANT USAGE ON SCHEMA public TO #{role}")
    conn.execute("GRANT SELECT ON ALL TABLES IN SCHEMA public TO #{role}")
    runtime_sql = Rails.root.join('../plan/gate-1/phase1-runtime.sql')
    File.readlines(runtime_sql).map(&:strip).select { |l| l.start_with?('GRANT ') }.each do |stmt|
      conn.execute(stmt.gsub('gate1_runtime', role))
    end

    ledger = described_class.new(redis: redis)
    ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 400, profile: profile, turn_id: 'rls-a', attempt_no: 1)
    ledger.reserve!(account_id: shop_b.id, reserved_micro_bdt: 700, profile: profile, turn_id: 'rls-b', attempt_no: 1)

    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a) do
      conn.execute("SET LOCAL ROLE #{role}")
      expect(Plugent::LlmAttemptLedger.pluck(:account_id)).to eq([shop_a.id])
      expect(Plugent::LlmBudgetWindow.distinct.pluck(:account_id)).to eq([shop_a.id])
      expect(Plugent::LlmPlatformBudget.count).to eq(0)
    end

    Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b) do
      conn.execute("SET LOCAL ROLE #{role}")
      expect(Plugent::LlmAttemptLedger.pluck(:account_id)).to eq([shop_b.id])
      expect(Plugent::LlmAttemptLedger.where(account_id: shop_a.id).count).to eq(0)
    end
  ensure
    conn.execute("DROP OWNED BY #{role}") if conn.select_value("SELECT 1 FROM pg_roles WHERE rolname = '#{role}'")
    conn.execute("DROP ROLE IF EXISTS #{role}")
  end

  it 'evaluates dispatch_guard inside mark_dispatching! under session advisory lock and fences superseded claims (F9)', :aggregate_failures do
    ledger = described_class.new(redis: redis)
    control = Plugent::Assistant::LlmControlStore.new.current
    reservation = ledger.reserve!(account_id: shop_a.id, reserved_micro_bdt: 1_000, profile: profile,
                                  turn_id: 'f9-turn-1', attempt_no: 1, claim_token: 'claim-a')
    lock_key = Plugent::Assistant::PreviewSessionCoordinator.lock_key(account_id: shop_a.id, actor_id: 1, session_key: 's-1')
    ok = ledger.mark_dispatching!(
      account_id: shop_a.id, attempt_id: reservation.attempt_id, claim_token: 'claim-a',
      expected_generation: control.generation, session_lock_key: lock_key
    ) { false }

    expect(ok).to be(false)
    expect(Plugent::LlmAttemptLedger.find(reservation.attempt_id).state).to eq('reserved')
    expect(ledger.cancel_before_dispatch!(account_id: shop_a.id, attempt_id: reservation.attempt_id)).to be(true)
    expect(Plugent::LlmAttemptLedger.find(reservation.attempt_id).state).to eq('cancelled_before_dispatch')
    expect(ledger.shop_daily_usage(shop_a.id)[:reserved_micro_bdt]).to eq(0)
  end
end
