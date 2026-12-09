# frozen_string_literal: true

module Plugent::Assistant
  class ConversationState
    APPLY = <<~LUA.freeze
      local waiting = redis.call('HGET', KEYS[1], 'reason')
      if waiting then return {0, waiting} end
      if ARGV[1] ~= '' then redis.call('HSET', KEYS[1], 'reason', ARGV[1]) end
      local first = redis.call('HSETNX', KEYS[1], 'disclosed', 'yes')
      return {first, ''}
    LUA

    def initialize(redis: Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence))
      @redis = redis
    end

    def apply(account_id, conversation_key, handoff_reason)
      key = redis_key(account_id, conversation_key)
      first, waiting_reason = @redis.eval(APPLY, keys: [key], argv: [handoff_reason.to_s])
      { first: first == 1, waiting_reason: waiting_reason.presence }
    end

    def waiting_reason(account_id, conversation_key)
      @redis.hget(redis_key(account_id, conversation_key), 'reason')
    end

    def first_zone_question?(account_id, conversation_key)
      @redis.hsetnx(redis_key(account_id, conversation_key), 'zone_question', 'yes')
    end

    def clear_zone_question(account_id, conversation_key)
      @redis.hdel(redis_key(account_id, conversation_key), 'zone_question')
    end

    def remembered_item(account_id, conversation_key)
      @redis.get("#{redis_key(account_id, conversation_key)}:item")&.to_i
    end

    def remember_item(account_id, conversation_key, item_id)
      @redis.set("#{redis_key(account_id, conversation_key)}:item", item_id, ex: 30.minutes.to_i)
    end

    def remembered_pair(account_id, conversation_key)
      @redis.get("#{redis_key(account_id, conversation_key)}:pair")&.split(',')&.map(&:to_i)
    end

    def remember_pair(account_id, conversation_key, item_ids)
      key = "#{redis_key(account_id, conversation_key)}:pair"
      if item_ids.size == 2
        @redis.set(key, item_ids.join(','), ex: 30.minutes.to_i)
      else
        @redis.del(key)
      end
    end

    private

    def redis_key(account_id, conversation_key)
      "plugent:assistant:conversation:#{account_id}:#{Digest::SHA256.hexdigest(conversation_key)}"
    end
  end
end
