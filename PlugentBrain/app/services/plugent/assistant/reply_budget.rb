# frozen_string_literal: true

module Plugent::Assistant
  class ReplyBudget
    # Rate checks and reservations are atomic across Rails processes.
    RESERVE = <<~LUA.freeze
      local turns = tonumber(redis.call('GET', KEYS[1]) or '0')
      if turns >= 5 then return 1 end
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

    private

    def spend(key, amount, limit)
      date = Time.current.in_time_zone('Asia/Dhaka').to_date
      result = @redis.eval(SPEND, keys: ["#{key}:#{date}"], argv: [amount, limit])
      result.zero? ? nil : 'shop_quota_exceeded'
    end
  end
end
