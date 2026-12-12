# frozen_string_literal: true

class Plugent::Assistant::ConversationMemory
  TTL = 30.minutes.to_i
  MAX_MESSAGES = 12
  MAX_ENTRY_CHARS = 1_500

  APPEND_LUA = <<~LUA
    redis.call('RPUSH', KEYS[1], ARGV[1], ARGV[2])
    redis.call('LTRIM', KEYS[1], -tonumber(ARGV[3]), -1)
    redis.call('EXPIRE', KEYS[1], tonumber(ARGV[4]))
    return redis.call('LLEN', KEYS[1])
  LUA

  def initialize(redis: default_redis, ttl: TTL, max_messages: MAX_MESSAGES)
    @redis = redis
    @ttl = ttl.to_i
    @max_messages = max_messages.to_i.clamp(2, 30)
  end

  def read(account_id:, session_key:)
    return [] unless valid_scope?(account_id, session_key)

    raw_entries = @redis.lrange(redis_key(account_id, session_key), -@max_messages, -1)
    Array(raw_entries).filter_map { |raw| parse_entry(raw) }
  end

  def append(account_id:, session_key:, user_message:, assistant_message:)
    return 0 unless valid_scope?(account_id, session_key)

    user_json = encode_entry('user', user_message)
    assistant_json = encode_entry('assistant', assistant_message)
    return 0 unless user_json && assistant_json

    @redis.eval(APPEND_LUA, keys: [redis_key(account_id, session_key)], argv: [user_json, assistant_json, @max_messages, @ttl])
  end

  def clear(account_id:, session_key:)
    return unless valid_scope?(account_id, session_key)

    @redis.del(redis_key(account_id, session_key))
  end

  private

  def default_redis
    Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
  end

  def valid_scope?(account_id, session_key)
    account_id.is_a?(Integer) && account_id.positive? && session_key.is_a?(String) && session_key.bytesize.between?(1, 200)
  end

  def encode_entry(role, content)
    text = content.to_s.strip
    return if text.empty?

    JSON.generate(role: role, content: text.slice(0, MAX_ENTRY_CHARS))
  end

  def parse_entry(raw)
    parsed = JSON.parse(raw)
    return unless parsed.is_a?(Hash) && %w[user assistant].include?(parsed['role']) && parsed['content'].is_a?(String)

    { role: parsed['role'], content: parsed['content'].slice(0, MAX_ENTRY_CHARS) }
  rescue JSON::ParserError
    nil
  end

  def redis_key(account_id, session_key)
    "plugent:assistant:memory:#{account_id}:#{Digest::SHA256.hexdigest(session_key)}"
  end
end
