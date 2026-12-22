# frozen_string_literal: true

class Plugent::Assistant::ReplyBudget
  PREVIEW_TURNS_PER_MINUTE = 5
  DEFAULT_FALLBACK_RATE = BigDecimal(0)
  Rejected = Class.new(StandardError)
  # Rate checks and photo caps are atomic across Rails processes.
  RESERVE = <<~LUA.freeze
    local turns = tonumber(redis.call('GET', KEYS[1]) or '0')
    if turns >= #{PREVIEW_TURNS_PER_MINUTE} then return 1 end
    local current = redis.call('INCR', KEYS[1])
    if current == 1 then redis.call('EXPIRE', KEYS[1], 60) end
    return 0
  LUA

  SPEND = <<~LUA
    local used = tonumber(redis.call('GET', KEYS[1]) or '0')
    local reservation = tonumber(ARGV[1])
    if used + reservation > tonumber(ARGV[2]) then return 2 end
    redis.call('INCRBY', KEYS[1], reservation)
    if used == 0 then redis.call('EXPIRE', KEYS[1], 172800) end
    return 0
  LUA

  def initialize(redis: default_redis, ledger: nil)
    @redis = redis
    @ledger = ledger || Plugent::Assistant::SpendLedger.new(redis: redis)
  end

  def rate(account_id, customer_key)
    digest = Digest::SHA256.hexdigest(customer_key)
    result = @redis.eval(RESERVE, keys: ["plugent:reply:rate:#{account_id}:#{digest}"])
    result.zero? ? nil : 'customer_rate_limited'
  rescue Redis::BaseError
    'budget_unavailable'
  end

  def reserve(account_id, micro_bdt)
    reserve_attempt(account_id: account_id, micro_bdt: micro_bdt, turn_id: SecureRandom.uuid, attempt_no: 1)
    nil
  rescue Rejected => e
    e.message
  rescue ActiveRecord::ActiveRecordError, PG::Error, ArgumentError
    'budget_unavailable'
  end

  def reserve_attempt(account_id:, micro_bdt:, turn_id:, attempt_no: 1, meta: {})
    profile = build_ledger_profile(meta)
    @ledger.reserve!(
      account_id: account_id, reserved_micro_bdt: micro_bdt, profile: profile,
      turn_id: turn_id, attempt_no: attempt_no, claim_token: meta[:claim_token], wire_bytes: meta[:wire_bytes],
      profile_fingerprint: meta[:profile_fingerprint]
    )
  rescue ActiveRecord::ActiveRecordError, PG::Error, ArgumentError
    raise Rejected, 'budget_unavailable'
  end

  def mark_dispatching(account_id:, attempt_id:, claim_token: nil, expected_generation: nil, session_lock_key: nil, &)
    @ledger.mark_dispatching!(
      account_id: account_id, attempt_id: attempt_id, claim_token: claim_token,
      expected_generation: expected_generation, session_lock_key: session_lock_key, &
    )
  rescue ActiveRecord::ActiveRecordError, PG::Error
    false
  end

  def settle_attempt(account_id:, attempt_id:, usage: nil, telemetry: {})
    return unless attempt_id

    @ledger.settle!(
      account_id: account_id, attempt_id: attempt_id, usage: usage,
      http_status: telemetry[:http_status], failure_class: telemetry[:failure_class],
      provider_error_code: telemetry[:provider_error_code]
    )
  rescue ActiveRecord::ActiveRecordError, PG::Error => e
    Rails.logger.warn(event: 'plugent_spend_settlement_failed', attempt_id: attempt_id, error_class: e.class.name)
    nil
  end

  def cancel_before_dispatch(account_id:, attempt_id:)
    return false unless attempt_id

    @ledger.cancel_before_dispatch!(account_id: account_id, attempt_id: attempt_id)
  rescue ActiveRecord::ActiveRecordError, PG::Error
    false
  end

  def reserve_photo(account_id)
    limit = Integer(ENV.fetch('PLUGENT_PHOTO_DAILY_LIMIT', '100'), 10)
    spend("plugent:reply:photo:#{account_id}", 1, limit)
  rescue Redis::BaseError, ArgumentError
    'budget_unavailable'
  end

  def usage(account_id)
    date = usage_date
    ledger_usage = @ledger.shop_daily_usage(account_id)
    photos = @redis.get("plugent:reply:photo:#{account_id}:#{date}").to_i
    {
      date: date.iso8601, photo_attempts: photos, photo_limit: Integer(ENV.fetch('PLUGENT_PHOTO_DAILY_LIMIT', '100'), 10),
      model_reserved_micro_bdt: ledger_usage[:reserved_micro_bdt],
      model_settled_micro_bdt: ledger_usage[:settled_micro_bdt],
      model_limit_micro_bdt: ledger_usage[:limit_micro_bdt],
      preview_turns_per_minute: PREVIEW_TURNS_PER_MINUTE
    }
  rescue Redis::BaseError, ActiveRecord::ActiveRecordError, PG::Error, ArgumentError
    raise Plugent::RequestError.new(:service_unavailable, 'budget_unavailable')
  end

  private

  def build_ledger_profile(meta)
    return meta[:profile] if meta[:profile].is_a?(Plugent::Assistant::LlmProfile)

    rates = meta[:rates] || [DEFAULT_FALLBACK_RATE, DEFAULT_FALLBACK_RATE]
    Plugent::Assistant::LlmProfile.new(
      key: meta[:profile_key].presence || 'legacy_env',
      provider: meta[:provider].presence || 'groq',
      model: meta[:model].presence || 'unknown',
      input_rate_usd_per_m: rates.first, output_rate_usd_per_m: rates.last,
      cached_input_rate_usd_per_m: meta[:cached_input_rate]
    )
  end

  def spend(key, amount, limit)
    result = @redis.eval(SPEND, keys: ["#{key}:#{usage_date}"], argv: [amount, limit])
    result.zero? ? nil : 'shop_quota_exceeded'
  end

  def usage_date
    Time.current.in_time_zone('Asia/Dhaka').to_date
  end

  def default_redis
    Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
  end
end
