# frozen_string_literal: true

class Plugent::Assistant::SpendLedger
  TIMEZONE = 'Asia/Dhaka'
  CONVERSION_RULE = 'ceil_usd_x_rate_micro_bdt'

  Reservation = Data.define(:attempt_id, :account_id, :turn_id, :attempt_no, :reserved_micro_bdt, :period_date, :period_month)

  def initialize(redis: default_redis, clock: -> { Time.current })
    @redis = redis
    @clock = clock
    @windows = Plugent::Assistant::SpendLedgerWindows.new(redis: redis)
  end

  def reserve!(account_id:, reserved_micro_bdt:, profile:, **meta)
    amount = validate_amount!(reserved_micro_bdt)
    rates = validate_profile_rates!(profile)
    Plugent::Assistant::CacheUsage.check_rate!(profile, rates)
    date, month = current_periods
    attempt = with_assistant_ledger_tx(account_id) do
      windows = @windows.lock_all!(account_id: account_id, date: date, month: month)
      @windows.carry_over_redis!(account_id: account_id, date: date, windows: windows)
      @windows.enforce_caps!(amount: amount, windows: windows)
      create_attempt_and_debit!(account_id: account_id, amount: amount, profile: profile, rates: rates,
                                date: date, month: month, windows: windows, meta: meta)
    end
    build_reservation(attempt)
  end

  def mark_dispatching!(account_id:, attempt_id:, claim_token: nil, expected_generation: nil, session_lock_key: nil)
    with_assistant_ledger_tx(account_id) do
      Plugent::Assistant::PreviewSessionCoordinator.acquire_in_transaction!(Account.connection, session_lock_key)
      return false unless Plugent::LlmRuntimeControl.dispatch_allowed?(expected_generation)

      attempt = Plugent::LlmAttemptLedger.lock('FOR UPDATE').find_by(id: attempt_id, account_id: account_id)
      return false unless claim_matches?(attempt, claim_token)
      return false if block_given? && !yield

      attempt.update!(state: 'dispatching', dispatched_at: @clock.call)
      true
    end
  end

  def claim_matches?(attempt, claim_token)
    attempt&.state == 'reserved' && (claim_token.blank? || attempt.claim_token.blank? || attempt.claim_token == claim_token)
  end

  def settle!(account_id:, attempt_id:, usage: nil, **telemetry)
    with_assistant_ledger_tx(account_id) do
      attempt = Plugent::LlmAttemptLedger.lock('FOR UPDATE').find_by(id: attempt_id, account_id: account_id)
      return attempt unless attempt && %w[reserved dispatching unknown].include?(attempt.state)

      windows = @windows.lock_all!(account_id: account_id, date: attempt.period_date, month: attempt.period_month)
      apply_settlement!(attempt, windows, usage: usage, telemetry: telemetry)
    end
  end

  def cancel_before_dispatch!(account_id:, attempt_id:)
    with_assistant_ledger_tx(account_id) do
      attempt = Plugent::LlmAttemptLedger.lock('FOR UPDATE').find_by(id: attempt_id, account_id: account_id)
      return false unless attempt&.state == 'reserved'

      windows = @windows.lock_all!(account_id: account_id, date: attempt.period_date, month: attempt.period_month)
      @windows.adjust!(windows, -attempt.reserved_micro_bdt, 0)
      attempt.update!(state: 'cancelled_before_dispatch', settled_micro_bdt: 0, settled_at: @clock.call)
      true
    end
  end

  def shop_daily_usage(account_id)
    date, = current_periods
    with_assistant_ledger_tx(account_id) do
      window = Plugent::LlmBudgetWindow.find_by(account_id: account_id, period_kind: 'daily', period_key: date.iso8601)
      redis_leftover = window&.migrated_redis_micro_bdt.to_i.positive? ? 0 : @windows.read_legacy_redis_spend(account_id, date)
      {
        reserved_micro_bdt: (window&.reserved_micro_bdt || 0) + redis_leftover,
        settled_micro_bdt: window&.settled_micro_bdt || 0,
        limit_micro_bdt: @windows.cap(:shop_daily)
      }
    end
  end

  def platform_daily_usage(account_id:)
    date, = current_periods
    with_assistant_ledger_tx(account_id) do
      window = Plugent::LlmPlatformBudget.find_by(period_kind: 'daily', period_key: date.iso8601)
      {
        reserved_micro_bdt: window&.reserved_micro_bdt || 0,
        settled_micro_bdt: window&.settled_micro_bdt || 0,
        limit_micro_bdt: @windows.cap(:platform_daily)
      }
    end
  end

  private

  def with_assistant_ledger_tx(account_id)
    Account.connection_pool.with_connection do |connection|
      Account.uncached do
        Account.transaction(requires_new: connection.transaction_open?) do
          set_local(connection, 'plugent.runtime_role', 'assistant')
          set_local(connection, 'plugent.account_id', account_id)
          set_local(connection, 'plugent.actor_id', '')
          yield
        end
      end
    end
  end

  def set_local(connection, key, value)
    args = [Arel::Nodes.build_quoted(key), Arel::Nodes.build_quoted(value.to_s), Arel::Nodes.build_quoted(true)]
    call = Arel::Nodes::NamedFunction.new('set_config', args)
    connection.select_value(Arel::SelectManager.new.project(call))
  end

  def create_attempt_and_debit!(attrs)
    attempt = Plugent::LlmAttemptLedger.create!(attempt_attributes(attrs))
    @windows.adjust!(attrs[:windows], attrs[:amount], 0)
    attempt
  end

  def attempt_attributes(attrs)
    meta = attrs[:meta]
    profile = attrs[:profile]
    {
      account_id: attrs[:account_id], turn_id: meta.fetch(:turn_id), attempt_no: meta.fetch(:attempt_no, 1),
      profile_key: profile.key, profile_fingerprint: meta[:profile_fingerprint].presence || profile.fingerprint,
      provider: profile.provider, model: profile.model, state: 'reserved',
      period_date: attrs[:date], period_month: attrs[:month], reserved_micro_bdt: attrs[:amount],
      usd_to_bdt_rate: Plugent::Assistant::ProviderPricing.usd_to_bdt_rate, conversion_rule: CONVERSION_RULE,
      input_rate_usd_per_m: attrs[:rates].first, output_rate_usd_per_m: attrs[:rates].last,
      cached_input_rate_usd_per_m: profile.try(:cached_input_rate_usd_per_m),
      claim_token: meta[:claim_token], wire_bytes: meta[:wire_bytes]
    }
  end

  def apply_settlement!(attempt, windows, usage:, telemetry:)
    actual = compute_actual_micro_bdt(attempt, usage)
    common = settlement_fields(telemetry)
    if actual.nil?
      attempt.update!(common.merge(state: 'unknown'))
      return attempt
    end

    @windows.adjust!(windows, actual - attempt.reserved_micro_bdt, actual)
    cached = @windows.record_cache!(windows.first, usage)
    attempt.update!(common.merge(state: 'settled', settled_micro_bdt: actual,
                                 input_tokens: usage[:input_tokens], output_tokens: usage[:output_tokens],
                                 thinking_tokens: usage[:thinking_tokens], cached_input_tokens: cached))
    attempt
  end

  def settlement_fields(telemetry)
    { http_status: telemetry[:http_status], failure_class: telemetry[:failure_class],
      provider_error_code: telemetry[:provider_error_code], settled_at: @clock.call }
  end

  def compute_actual_micro_bdt(attempt, usage)
    tokens = extract_usage_tokens(usage)
    return unless tokens
    return if unrated_positive_reservation?(attempt)

    (Plugent::Assistant::CacheUsage.settled_microusd(attempt, *tokens, usage) * attempt.usd_to_bdt_rate).ceil
  end

  def unrated_positive_reservation?(attempt)
    attempt.reserved_micro_bdt.positive? && attempt.input_rate_usd_per_m.zero? && attempt.output_rate_usd_per_m.zero?
  end

  def extract_usage_tokens(usage)
    return unless usage.is_a?(Hash)

    input = usage[:input_tokens]
    output = usage[:output_tokens]
    thinking = usage.fetch(:thinking_tokens, 0) || 0
    return unless [input, output, thinking].all? { |count| count.is_a?(Integer) && count >= 0 }

    [input, output, thinking]
  end

  def validate_amount!(value)
    amount = value.to_i
    raise Plugent::Assistant::ReplyBudget::Rejected, 'invalid_reservation' if amount.negative?

    amount
  end

  def validate_profile_rates!(profile)
    rates = profile&.rates
    return rates if rates.is_a?(Array) && rates.size == 2 && rates.all? { |rate| rate.is_a?(BigDecimal) && rate >= 0 }

    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured'
  end

  def current_periods
    now = @clock.call.in_time_zone(TIMEZONE)
    [now.to_date, now.strftime('%Y-%m')]
  end

  def default_redis
    Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
  end

  def build_reservation(attempt)
    Reservation.new(
      attempt_id: attempt.id, account_id: attempt.account_id, turn_id: attempt.turn_id,
      attempt_no: attempt.attempt_no, reserved_micro_bdt: attempt.reserved_micro_bdt,
      period_date: attempt.period_date, period_month: attempt.period_month
    )
  end
end
