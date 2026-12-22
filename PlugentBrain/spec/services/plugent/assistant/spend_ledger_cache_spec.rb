# frozen_string_literal: true

require 'rails_helper'

# docs/SEARCH-AND-CACHING-PLAN.md A6: reserve at full price, settle reused prompt tokens at the cached rate.
RSpec.describe Plugent::Assistant::SpendLedger do
  self.use_transactional_tests = false

  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let!(:shop) { create(:account, name: 'Cache Ledger Shop') }
  let(:ledger) { described_class.new(redis: redis) }
  let(:clock) { -> { Time.zone.parse('2026-12-21 10:00:00 +06:00') } }
  let(:profile) { profile_with(cached_input_rate_usd_per_m: '0.10') }

  before { clean_platform_budgets }

  after do
    clean_platform_budgets
    shop.destroy!
  end

  def clean_platform_budgets
    ActiveRecord::Base.connection_pool.with_connection do |conn|
      conn.transaction do
        conn.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
        conn.execute("SELECT set_config('plugent.account_id', '#{shop.id}', true)")
        conn.execute("SELECT set_config('plugent.actor_id', '', true)")
        Plugent::LlmPlatformBudget.delete_all
      end
    end
  end

  def profile_with(**rates)
    Plugent::Assistant::LlmProfile.new(
      key: 'cached', provider: 'openai_compatible', model: 'laguna-xs-2-1', base_url: 'https://api.example.test/v1',
      input_rate_usd_per_m: '0.40', output_rate_usd_per_m: '1.60', **rates
    )
  end

  def settle(usage, profile: self.profile, reserve: 900_000)
    reservation = ledger.reserve!(account_id: shop.id, reserved_micro_bdt: reserve, profile: profile,
                                  turn_id: "turn-#{SecureRandom.hex(4)}", attempt_no: 1)
    ledger.settle!(account_id: shop.id, attempt_id: reservation.attempt_id, usage: usage, http_status: 200)
  end

  def cost(input:, output:, cached: 0, cached_rate: '0.10')
    microusd = (BigDecimal('0.40') * (input - cached)) + (BigDecimal(cached_rate) * cached) + (BigDecimal('1.60') * output)
    (microusd * 125).ceil
  end

  it 'keeps the full reservation and charges reported cached tokens at the snapshotted cached rate' do
    attempt = settle({ input_tokens: 3000, output_tokens: 200, cached_input_tokens: 2816 })

    expect(attempt.reserved_micro_bdt).to eq(900_000)
    expect(attempt.cached_input_rate_usd_per_m).to eq(BigDecimal('0.10'))
    expect(attempt.cached_input_tokens).to eq(2816)
    expect(attempt.settled_micro_bdt).to eq(cost(input: 3000, output: 200, cached: 2816))
    expect(attempt.settled_micro_bdt).to be < cost(input: 3000, output: 200)
  end

  it 'charges the full input rate when the profile has no cached rate or the provider reports none' do
    unpriced_cache = settle({ input_tokens: 3000, output_tokens: 200, cached_input_tokens: 2816 }, profile: profile_with)
    unreported = settle({ input_tokens: 3000, output_tokens: 200 })

    expect(unpriced_cache.cached_input_rate_usd_per_m).to be_nil
    expect(unpriced_cache.cached_input_tokens).to eq(2816)
    expect(unpriced_cache.settled_micro_bdt).to eq(cost(input: 3000, output: 200))
    expect(unreported.cached_input_tokens).to be_nil
    expect(unreported.settled_micro_bdt).to eq(cost(input: 3000, output: 200))
  end

  it 'carries the cached rate from the registry profile through the adapter meta used on real turns' do
    env = { 'PLUGENT_LLM_PROFILES_JSON' => nil, 'PLUGENT_LLM_PROVIDER' => 'openai_compatible',
            'PLUGENT_OPENAI_COMPATIBLE_MODEL' => 'laguna-xs-2-1', 'PLUGENT_OPENAI_COMPATIBLE_RATES_MODEL' => 'laguna-xs-2-1',
            'PLUGENT_OPENAI_COMPATIBLE_INPUT_RATE_USD_PER_M' => '0.40', 'PLUGENT_OPENAI_COMPATIBLE_OUTPUT_RATE_USD_PER_M' => '1.60',
            'PLUGENT_OPENAI_COMPATIBLE_CACHED_INPUT_RATE_USD_PER_M' => '0.10' }
    previous = env.keys.index_with { |name| ENV.fetch(name, nil) }
    env.each { |name, value| value.nil? ? ENV.delete(name) : ENV[name] = value }
    registry = Plugent::Assistant::LlmProfileRegistry.new
    meta = registry.send(:build_adapter, registry.default_profile).send(:attempt_meta, Struct.new(:body).new('{}'))
    reservation = Plugent::Assistant::ReplyBudget.new(redis: redis, ledger: ledger)
                                                 .reserve_attempt(account_id: shop.id, micro_bdt: 900_000, turn_id: 'meta-path', meta: meta)
    attempt = ledger.settle!(account_id: shop.id, attempt_id: reservation.attempt_id, http_status: 200,
                             usage: { input_tokens: 3000, output_tokens: 200, cached_input_tokens: 2816 })

    expect(meta[:cached_input_rate]).to eq(BigDecimal('0.10'))
    expect(attempt.cached_input_rate_usd_per_m).to eq(BigDecimal('0.10'))
    expect(attempt.settled_micro_bdt).to eq(cost(input: 3000, output: 200, cached: 2816))
  ensure
    previous&.each { |name, value| value.nil? ? ENV.delete(name) : ENV[name] = value }
  end

  it 'rejects a cached rate above the input rate before reserving' do
    too_high = profile_with(cached_input_rate_usd_per_m: '0.50')
    expect { ledger.reserve!(account_id: shop.id, reserved_micro_bdt: 500, profile: too_high, turn_id: 'too-high', attempt_no: 1) }
      .to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured')
  end

  it 'ignores impossible cached counts instead of discounting them' do
    [3001, -1, '2816', 12.5].each do |cached|
      attempt = settle({ input_tokens: 3000, output_tokens: 200, cached_input_tokens: cached })
      expect(attempt.cached_input_tokens).to be_nil
      expect(attempt.settled_micro_bdt).to eq(cost(input: 3000, output: 200))
    end
  end

  it 'adds reporting attempts to the platform daily cache totals that Platform Admin reads' do
    described_class.new(redis: redis, clock: clock).then do |dated|
      [[3000, 2816], [1000, 0]].each do |input, cached|
        reservation = dated.reserve!(account_id: shop.id, reserved_micro_bdt: 900_000, profile: profile,
                                     turn_id: "turn-#{input}", attempt_no: 1)
        dated.settle!(account_id: shop.id, attempt_id: reservation.attempt_id,
                      usage: { input_tokens: input, output_tokens: 10, cached_input_tokens: cached }, http_status: 200)
      end
      reservation = dated.reserve!(account_id: shop.id, reserved_micro_bdt: 900_000, profile: profile, turn_id: 'unreported', attempt_no: 1)
      dated.settle!(account_id: shop.id, attempt_id: reservation.attempt_id, usage: { input_tokens: 5000, output_tokens: 10 }, http_status: 200)
    end

    today = Plugent::Assistant::CacheUsage.today(clock: clock)
    expect(today).to have_attributes(date: Date.new(2026, 12, 21), reported_input_tokens: 4000, cached_input_tokens: 2816, percent: 70)
    expect(Plugent::Assistant::CacheUsage.today(clock: -> { Time.zone.parse('2026-12-22 10:00:00 +06:00') }).percent).to be_nil
  end
end
