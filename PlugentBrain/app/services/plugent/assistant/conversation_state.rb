# frozen_string_literal: true

class Plugent::Assistant::ConversationState
  CONTEXT_TTL = 30.minutes.to_i

  APPLY = <<~LUA
    local waiting = redis.call('HGET', KEYS[1], 'reason')
    if waiting then
      if ARGV[3] == '1' then redis.call('EXPIRE', KEYS[1], ARGV[2]) end
      return {0, waiting}
    end
    if ARGV[1] ~= '' then redis.call('HSET', KEYS[1], 'reason', ARGV[1]) end
    for index = 2, #KEYS do
      local value = ARGV[index + 2]
      if value == '' then
        redis.call('DEL', KEYS[index])
      else
        redis.call('SET', KEYS[index], value, 'EX', ARGV[2])
      end
    end
    local first = redis.call('HSETNX', KEYS[1], 'disclosed', 'yes')
    if ARGV[3] == '1' then redis.call('EXPIRE', KEYS[1], ARGV[2]) end
    return {first, ''}
  LUA

  ZONE_QUESTION = <<~LUA
    local first = redis.call('HSETNX', KEYS[1], 'zone_question', 'yes')
    if ARGV[1] == '1' then redis.call('EXPIRE', KEYS[1], ARGV[2]) end
    return first
  LUA

  def initialize(redis: Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence))
    @redis = redis
  end

  def apply(account_id, conversation_key, handoff_reason, context: {})
    key = redis_key(account_id, conversation_key)
    updates = { item: context[:product]&.compact&.join(':'), pair: context[:pair]&.join(','), area: context[:delivery_area] }.compact
    keys = [key, *updates.keys.map { |field| "#{key}:#{field}" }]
    preview = conversation_key.start_with?('preview:') ? 1 : 0
    first, waiting_reason = @redis.eval(APPLY, keys: keys, argv: [handoff_reason.to_s, CONTEXT_TTL, preview, *updates.values])
    { first: first == 1, waiting_reason: waiting_reason.presence }
  end

  def waiting_reason(account_id, conversation_key)
    @redis.hget(redis_key(account_id, conversation_key), 'reason')
  end

  def first_zone_question?(account_id, conversation_key)
    preview = conversation_key.start_with?('preview:') ? 1 : 0
    @redis.eval(ZONE_QUESTION, keys: [redis_key(account_id, conversation_key)], argv: [preview, CONTEXT_TTL]) == 1
  end

  def clear_zone_question(account_id, conversation_key)
    @redis.hdel(redis_key(account_id, conversation_key), 'zone_question')
  end

  def remembered_context(account_id, conversation_key, include_pair: false)
    key = redis_key(account_id, conversation_key)
    keys = ["#{key}:item", "#{key}:area"]
    keys << "#{key}:pair" if include_pair
    product, area, pair = @redis.mget(*keys)
    # A legacy item value contains just the item ID.
    item_id, variant_id = product.to_s.split(':', 2).map(&:to_i)
    { item_id: item_id, variant_id: variant_id, remembered_area: area,
      pending_delivery_area: @redis.hexists(key, 'zone_question'), item_ids: pair&.split(',')&.map(&:to_i) }.compact
  end

  def self.redis_key(account_id, conversation_key)
    "plugent:assistant:conversation:#{account_id}:#{Digest::SHA256.hexdigest(conversation_key)}"
  end

  private

  def redis_key(account_id, conversation_key)
    self.class.redis_key(account_id, conversation_key)
  end
end
