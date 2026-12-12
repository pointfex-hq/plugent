# frozen_string_literal: true

class Plugent::Assistant::ReplyBudget
  PREVIEW_TURNS_PER_MINUTE = 5
  MIN_INPUT_TOKENS = 256
  MAX_INPUT_TOKENS = 16_384
  # Rate checks and reservations are atomic across Rails processes.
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

  def self.estimate_micro_bdt(provider:, messages:, tool_definitions: [])
    return 0 unless provider.respond_to?(:reservation_microusd)

    msg_bytes = messages.sum { |msg| msg.content.to_s.bytesize + (msg.tool_calls.size * 120) }
    tool_bytes = tool_definitions.any? ? JSON.generate(tool_definitions.map(&:to_h)).bytesize : 0
    input_tokens = ((msg_bytes + tool_bytes) / 4.0).ceil.clamp(MIN_INPUT_TOKENS, MAX_INPUT_TOKENS)
    (provider.reservation_microusd(input_tokens) * Plugent::Assistant::GroundedReply::USD_BDT).ceil
  end

  def initialize(redis: Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence))
    @redis = redis
  end

  def rate(account_id, customer_key)
    digest = Digest::SHA256.hexdigest(customer_key)
    result = @redis.eval(RESERVE, keys: ["plugent:reply:rate:#{account_id}:#{digest}"])
    result.zero? ? nil : 'customer_rate_limited'
  rescue Redis::BaseError
    'budget_unavailable'
  end

  def reserve(account_id, micro_bdt)
    spend("plugent:reply:spend:#{account_id}", micro_bdt, daily_model_limit_micro_bdt)
  rescue Redis::BaseError, ArgumentError
    'budget_unavailable'
  end

  def reserve_photo(account_id)
    limit = Integer(ENV.fetch('PLUGENT_PHOTO_DAILY_LIMIT', '100'), 10)
    spend("plugent:reply:photo:#{account_id}", 1, limit)
  rescue Redis::BaseError, ArgumentError
    'budget_unavailable'
  end

  def usage(account_id)
    date = usage_date
    model, photos = @redis.mget("plugent:reply:spend:#{account_id}:#{date}", "plugent:reply:photo:#{account_id}:#{date}")
    { date: date.iso8601, photo_attempts: photos.to_i, photo_limit: Integer(ENV.fetch('PLUGENT_PHOTO_DAILY_LIMIT', '100'), 10),
      model_reserved_micro_bdt: model.to_i, model_limit_micro_bdt: daily_model_limit_micro_bdt,
      preview_turns_per_minute: PREVIEW_TURNS_PER_MINUTE }
  rescue Redis::BaseError, ArgumentError
    raise Plugent::RequestError.new(:service_unavailable, 'budget_unavailable')
  end

  private

  def spend(key, amount, limit)
    result = @redis.eval(SPEND, keys: ["#{key}:#{usage_date}"], argv: [amount, limit])
    result.zero? ? nil : 'shop_quota_exceeded'
  end

  def daily_model_limit_micro_bdt
    raw = ENV['PLUGENT_LLM_DAILY_MICRO_BDT'].presence || ENV.fetch('PLUGENT_GEMINI_DAILY_MICRO_BDT', '5000000')
    Integer(raw, 10)
  end

  def usage_date
    Time.current.in_time_zone('Asia/Dhaka').to_date
  end
end
