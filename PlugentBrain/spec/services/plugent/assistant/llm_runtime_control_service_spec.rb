# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::LlmRuntimeControlService do
  self.use_transactional_tests = false

  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let!(:shop) { create(:account, name: 'Control Switch Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let(:store) { Plugent::Assistant::LlmControlStore.new }
  let(:economy) do
    Plugent::Assistant::LlmProfile.new(
      key: 'economy', provider: 'groq', model: 'openai/gpt-oss-20b',
      base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_GROQ_KEY',
      input_rate_usd_per_m: '0.075', output_rate_usd_per_m: '0.30'
    )
  end
  let(:balanced) do
    Plugent::Assistant::LlmProfile.new(
      key: 'balanced', provider: 'gemini', model: 'gemini-2.5-flash-lite',
      base_url: 'https://generativelanguage.googleapis.com/v1beta', credential_alias: 'SYN_GEMINI_KEY',
      input_rate_usd_per_m: '0.10', output_rate_usd_per_m: '0.40'
    )
  end
  let(:registry) { Plugent::Assistant::LlmProfileRegistry.new(profiles: [economy, balanced]) }
  let(:service) { described_class.new(store: store, registry: registry) }

  before { clean_controls }

  after do
    clean_controls
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  it 'detects a queued turn through Redis and rejects its stale generation after a pause and resume' do
    turns = Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id, redis: redis)
    id = SecureRandom.uuid
    turns.create(request_id: id, preview_session_id: nil, text: 'fixture')
    expect(store.active_redis_turn_count(redis: redis)).to be_positive
    row = turns.claim(id)
    service.pause!(actor_id: owner.id, expected_lock_version: service.state.lock_version)
    service.resume!(actor_id: owner.id, expected_lock_version: service.state.lock_version)
    guard = Plugent::Assistant::Agent::BudgetGuard.new(budget: nil, rate_limiter: nil)
    trace = instance_double(Plugent::Assistant::Agent::TurnTrace, expected_generation: row.fetch(:expected_generation))
    expect { guard.check_generation!(trace) }.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'stale_generation')
  ensure
    turns.cancel(id)
  end

  it 'fences an attempt if an emergency pause lands after reservation' do
    ledger = Plugent::Assistant::SpendLedger.new(redis: redis)
    generation = service.state.generation
    attempt = ledger.reserve!(account_id: shop.id, reserved_micro_bdt: 300, profile: economy, turn_id: 'pause-race')
    service.pause!(actor_id: owner.id, expected_lock_version: service.state.lock_version)
    allowed = ledger.mark_dispatching!(account_id: shop.id, attempt_id: attempt.attempt_id, expected_generation: generation)
    expect(allowed).to be(false)
    expect(ledger.cancel_before_dispatch!(account_id: shop.id, attempt_id: attempt.attempt_id)).to be(true)
  end

  it 'runs the offline tool serializer before recording a verified profile' do
    with_env('SYN_GROQ_KEY' => 'synthetic', 'SYN_GEMINI_KEY' => 'synthetic') do
      [economy, balanced].each do |profile|
        service.verify_profile!(profile_key: profile.key, actor_id: 1) { |_candidate, router| router.replay_tool_contract? }
        expect(service.state.verified_fingerprints.dig(profile.key, 'fingerprint')).to eq(profile.fingerprint)
      end
    end
  end

  it 'rejects missing and unsuccessful replay evidence' do
    with_env('SYN_GROQ_KEY' => 'synthetic') do
      expect { service.verify_profile!(profile_key: 'economy', actor_id: 1) }
        .to raise_error(described_class::ProfileRejectedError, 'compatibility_replay_required')
      expect { service.verify_profile!(profile_key: 'economy', actor_id: 1) { false } }
        .to raise_error(described_class::ProfileRejectedError, 'compatibility_replay_failed')
      expect(service.state.verified_fingerprints).to be_empty
    end
  end

  it 'does not override an emergency pause during a drain' do
    with_env('SYN_GROQ_KEY' => 'synthetic') do
      service.verify_profile!(profile_key: 'economy', actor_id: 1) { true }
      expect do
        service.activate!(profile_key: 'economy', actor_id: 1, expected_lock_version: service.state.lock_version) do
          service.pause!(actor_id: 2, expected_lock_version: service.state.lock_version)
          0
        end
      end.to raise_error(described_class::StaleEditError)
      expect(service.state).to be_paused
      expect(service.state.active_profile_key).to be_nil
    end
  end

  it 'blocks dispatch if runtime controls or the active profile are unavailable' do
    allow(store).to receive(:current).and_raise(ActiveRecord::ConnectionNotEstablished)
    expect(store.paused?).to be(true)
    expect(service.resolve_active_router).not_to be_configured
  end

  it 'never routes a missing active profile to the environment provider' do
    allow(store).to receive(:current).and_return(Plugent::LlmRuntimeControl.new(active_profile_key: 'retired'))
    expect(service.resolve_active_router).not_to be_configured
  end

  def clean_controls
    store.with_control_tx do
      Plugent::LlmControlAudit.delete_all
      Plugent::LlmRuntimeControl.delete_all
    end
    ActiveRecord::Base.connection_pool.with_connection do |conn|
      conn.transaction do
        conn.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
        conn.execute("SELECT set_config('plugent.account_id', '#{shop.id}', true)")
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

  it 'verifies fingerprints, rejects unverified or stale edits, and switches without restart' do
    with_env('SYN_GROQ_KEY' => 'syn-groq-secret', 'SYN_GEMINI_KEY' => 'syn-gemini-secret') do
      expect do
        service.activate!(profile_key: 'economy', actor_id: 1, expected_lock_version: service.state.lock_version) { 0 }
      end.to raise_error(described_class::ProfileRejectedError, 'profile_unverified')

      service.verify_profile!(profile_key: 'economy', actor_id: 1) { |_p, _r| true }
      service.verify_profile!(profile_key: 'balanced', actor_id: 1) { |_p, _r| true }

      act1 = service.activate!(profile_key: 'economy', actor_id: 1, expected_lock_version: service.state.lock_version) { 0 }
      expect(act1[:ok]).to be(true)

      expect do
        service.activate!(profile_key: 'balanced', actor_id: 2, expected_lock_version: 0) { 0 }
      end.to raise_error(described_class::StaleEditError, 'stale_lock_version')

      act2 = service.activate!(profile_key: 'balanced', actor_id: 1, expected_lock_version: service.state.lock_version) { 0 }
      expect(act2[:control]).to have_attributes(active_profile_key: 'balanced', previous_profile_key: 'economy')
      expect(service.resolve_active_router.model).to eq('gemini-2.5-flash-lite')
    end
  end

  it 'fences stale worker generations and preserves spend across switch and restore' do
    with_env('SYN_GROQ_KEY' => 'syn-groq-secret', 'SYN_GEMINI_KEY' => 'syn-gemini-secret') do
      service.verify_profile!(profile_key: 'economy', actor_id: 1) { |_p, _r| true }
      service.verify_profile!(profile_key: 'balanced', actor_id: 1) { |_p, _r| true }
      act1 = service.activate!(profile_key: 'economy', actor_id: 1, expected_lock_version: service.state.lock_version) { 0 }
      gen_before = act1[:control].generation

      ledger = Plugent::Assistant::SpendLedger.new(redis: redis)
      ledger.reserve!(account_id: shop.id, reserved_micro_bdt: 500, profile: economy, turn_id: 'pre-switch', attempt_no: 1)

      act2 = service.activate!(profile_key: 'balanced', actor_id: 1, expected_lock_version: service.state.lock_version) { 0 }
      expect(store.generation_matches?(gen_before)).to be(false)
      expect(store.generation_matches?(act2[:control].generation)).to be(true)

      restored = service.restore_previous!(actor_id: 1, expected_lock_version: service.state.lock_version) { 0 }
      expect(restored[:ok]).to be(true)
      expect(restored[:control].active_profile_key).to eq('economy')
      expect(ledger.shop_daily_usage(shop.id)[:reserved_micro_bdt]).to eq(500)
    end
  end

  it 'leaves the old profile active and pauses on drain timeout, and blocks dispatch on emergency pause' do
    with_env('SYN_GROQ_KEY' => 'syn-groq-secret', 'SYN_GEMINI_KEY' => 'syn-gemini-secret') do
      service.verify_profile!(profile_key: 'economy', actor_id: 1) { |_p, _r| true }
      service.verify_profile!(profile_key: 'balanced', actor_id: 1) { |_p, _r| true }
      service.activate!(profile_key: 'economy', actor_id: 1, expected_lock_version: service.state.lock_version) { 0 }

      timeout_res = service.activate!(
        profile_key: 'balanced', actor_id: 1, expected_lock_version: service.state.lock_version, drain_timeout: 0.05
      ) { 2 }
      expect(timeout_res[:ok]).to be(false)
      expect(timeout_res[:reason_code]).to eq('drain_timeout')
      expect(timeout_res[:control].active_profile_key).to eq('economy')
      expect(timeout_res[:control].paused?).to be(true)
      expect(Plugent::Assistant::ProviderRateLimiter.new(redis: redis).paused?).to be(true)

      resumed = service.resume!(actor_id: 1, expected_lock_version: service.state.lock_version)
      expect(resumed.paused?).to be(false)
      expect(Plugent::Assistant::ProviderRateLimiter.new(redis: redis).paused?).to be(false)
    end
  end

  it 'denies shop owners access to control and audit tables under RLS' do
    role = 'plugent_ctrl_rls_role'
    conn = ActiveRecord::Base.connection
    conn.execute("DROP OWNED BY #{role}") if conn.select_value("SELECT 1 FROM pg_roles WHERE rolname = '#{role}'")
    conn.execute("DROP ROLE IF EXISTS #{role}")
    conn.execute("CREATE ROLE #{role} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
    conn.execute("GRANT USAGE ON SCHEMA public TO #{role}")
    conn.execute("GRANT SELECT ON ALL TABLES IN SCHEMA public TO #{role}")
    File.readlines(Rails.root.join('../plan/gate-1/phase1-runtime.sql')).map(&:strip).select { |l| l.start_with?('GRANT ') }.each do |stmt|
      conn.execute(stmt.gsub('gate1_runtime', role))
    end

    store.current(role: 'super_admin')
    Plugent::ShopContext.with(account_id: shop.id, actor: owner) do
      conn.execute("SET LOCAL ROLE #{role}")
      expect(Plugent::LlmRuntimeControl.count).to eq(0)
      expect(Plugent::LlmControlAudit.count).to eq(0)
    end
  ensure
    conn.execute("DROP OWNED BY #{role}") if conn.select_value("SELECT 1 FROM pg_roles WHERE rolname = '#{role}'")
    conn.execute("DROP ROLE IF EXISTS #{role}")
  end
end
