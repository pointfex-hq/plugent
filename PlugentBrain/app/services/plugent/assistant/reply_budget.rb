# frozen_string_literal: true

module Plugent::Assistant
  class ReplyBudget
    PREVIEW_TURNS_PER_MINUTE = 5
    # Rate checks and reservations are atomic across Rails processes.
    RESERVE = <<~LUA.freeze
      local turns = tonumber(redis.call('GET', KEYS[1]) or '0')
      if turns >= #{PREVIEW_TURNS_PER_MINUTE} then return 1 end
      local current = redis.call('INCR', KEYS[1])
      if current == 1 then redis.call('EXPIRE', KEYS[1], 60) end
      return 0
    LUA

    SPEND = <<~LUA.freeze
      local used = tonumber(redis.call('GET', KEYS[1]) or '0')
      local reservation = tonumber(ARGV[1])
      if used + reservation > tonumber(ARGV[2]) then return 2 end
      redis.call('INCRBY', KEYS[1], reservation)
      if used == 0 then redis.call('EXPIRE', KEYS[1], 172800) end
      return 0
    LUA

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
      limit = Integer(ENV.fetch('PLUGENT_GEMINI_DAILY_MICRO_BDT', '5000000'), 10)
      spend("plugent:reply:spend:#{account_id}", micro_bdt, limit)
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
        model_reserved_micro_bdt: model.to_i, model_limit_micro_bdt: Integer(ENV.fetch('PLUGENT_GEMINI_DAILY_MICRO_BDT', '5000000'), 10),
        preview_turns_per_minute: PREVIEW_TURNS_PER_MINUTE }
    rescue Redis::BaseError, ArgumentError
      raise Plugent::RequestError.new(:service_unavailable, 'budget_unavailable')
    end

    private

    def spend(key, amount, limit)
      result = @redis.eval(SPEND, keys: ["#{key}:#{usage_date}"], argv: [amount, limit])
      result.zero? ? nil : 'shop_quota_exceeded'
    end

    def usage_date
      Time.current.in_time_zone('Asia/Dhaka').to_date
    end
  end
end
