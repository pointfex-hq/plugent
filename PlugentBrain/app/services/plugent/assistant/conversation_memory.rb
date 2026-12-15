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

  COMMIT_LUA = <<~LUA
    local cur = 0
    local prev_policy = nil
    local ctx_raw = redis.call('GET', KEYS[2])
    if ctx_raw then
      local ok, decoded = pcall(cjson.decode, ctx_raw)
      if ok and type(decoded) == 'table' then
        if type(decoded.version) == 'number' then cur = decoded.version end
        if type(decoded.state) == 'table' then prev_policy = decoded.state.policy_revision end
      end
    end
    if ARGV[1] ~= '' and cur ~= tonumber(ARGV[1]) then return 0 end
    local next_state = cjson.decode(ARGV[4])
    local next_policy = type(next_state) == 'table' and next_state.policy_revision or nil
    if next_policy ~= nil and prev_policy ~= next_policy then
      redis.call('DEL', KEYS[1])
    end
    if ARGV[2] ~= '' and ARGV[3] ~= '' then
      redis.call('RPUSH', KEYS[1], ARGV[2], ARGV[3])
      redis.call('LTRIM', KEYS[1], -tonumber(ARGV[5]), -1)
      redis.call('EXPIRE', KEYS[1], tonumber(ARGV[6]))
    end
    local next_ver = cur + 1
    local payload = cjson.encode({ version = next_ver, commit_id = ARGV[7], state = next_state })
    redis.call('SET', KEYS[2], payload, 'EX', tonumber(ARGV[6]))
    return next_ver
  LUA

  INVALIDATE_IF_CURRENT_LUA = <<~LUA
    local ctx_raw = redis.call('GET', KEYS[2])
    if not ctx_raw then return 0 end
    local ok, decoded = pcall(cjson.decode, ctx_raw)
    if not ok or type(decoded) ~= 'table' then return 0 end
    local cur_cid = type(decoded.commit_id) == 'string' and decoded.commit_id or ''
    if cur_cid ~= ARGV[1] then return 0 end
    redis.call('DEL', KEYS[1], KEYS[2])
    return 1
  LUA

  attr_reader :ttl, :max_messages

  def initialize(redis: default_redis, ttl: TTL, max_messages: MAX_MESSAGES)
    @redis = redis
    @ttl = ttl.to_i
    @max_messages = max_messages.to_i.clamp(2, 30)
  end

  def read(account_id:, session_key:, policy_revision: nil)
    return [] unless valid_scope?(account_id, session_key)

    raw_entries = @redis.lrange(history_key(account_id, session_key), -@max_messages, -1)
    Array(raw_entries).filter_map { |raw| parse_entry(raw, policy_revision: policy_revision) }
  end

  def self.handoff_proposal(snapshot, revision)
    { expected_version: snapshot.fetch(:version), state: snapshot.fetch(:state).merge('policy_revision' => revision) }
  end

  def read_snapshot(account_id:, session_key:, policy_revision: nil, include_commit_id: false)
    return empty_snapshot(0, include_commit_id) unless valid_scope?(account_id, session_key)

    version, state, commit_id = read_context_record(account_id, session_key)
    return empty_snapshot(version, include_commit_id) if policy_revision.is_a?(Integer) && state['policy_revision'] != policy_revision

    snap = { version: version, history: read(account_id: account_id, session_key: session_key, policy_revision: policy_revision), state: state }
    include_commit_id ? snap.merge(commit_id: commit_id) : snap
  end

  def invalidate_if_current(account_id:, session_key:, commit_id:)
    return false unless valid_scope?(account_id, session_key)
    return false unless commit_id.nil? || (commit_id.is_a?(String) && commit_id.bytesize <= 128)

    @redis.eval(INVALIDATE_IF_CURRENT_LUA, keys: [history_key(account_id, session_key), context_key(account_id, session_key)],
                                           argv: [commit_id.to_s]) == 1
  end

  def append(account_id:, session_key:, user_message:, assistant_message:)
    return 0 unless valid_scope?(account_id, session_key)

    user_json = encode_entry('user', user_message)
    assistant_json = encode_entry('assistant', assistant_message)
    return 0 unless user_json && assistant_json

    @redis.eval(APPEND_LUA, keys: [history_key(account_id, session_key)], argv: [user_json, assistant_json, @max_messages, @ttl])
  end

  def commit_proposal(account_id:, session_key:, proposal:, expected_version: nil)
    return { committed: false, version: nil } unless valid_scope?(account_id, session_key) && proposal.is_a?(Hash)

    argv = commit_argv(proposal, expected_version: expected_version) + [SecureRandom.uuid]
    ver = @redis.eval(COMMIT_LUA, keys: [history_key(account_id, session_key), context_key(account_id, session_key)], argv: argv)
    ver.to_i.positive? ? { committed: true, version: ver.to_i } : { committed: false, version: nil }
  end

  def commit_argv(proposal, expected_version: nil)
    clean_state = Plugent::Assistant::Agent::SessionContext.sanitize(proposal[:state])
    policy_rev = clean_state['policy_revision']
    user_json = encode_entry('user', proposal[:user_message], policy_revision: policy_rev) || ''
    assistant_json = encode_entry('assistant', proposal[:assistant_message], policy_revision: policy_rev) || ''
    expected = expected_version.nil? ? '' : expected_version.to_i.to_s
    [expected, user_json, assistant_json, JSON.generate(clean_state), @max_messages.to_s, @ttl.to_s]
  end

  def clear(account_id:, session_key:)
    return unless valid_scope?(account_id, session_key)

    @redis.del(history_key(account_id, session_key), context_key(account_id, session_key))
  end

  def history_key(account_id, session_key)
    "plugent:assistant:memory:#{account_id}:#{Digest::SHA256.hexdigest(session_key)}"
  end

  def context_key(account_id, session_key)
    "plugent:assistant:context:#{account_id}:#{Digest::SHA256.hexdigest(session_key)}"
  end

  private

  def default_redis
    Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
  end

  def valid_scope?(account_id, session_key)
    account_id.is_a?(Integer) && account_id.positive? && session_key.is_a?(String) && session_key.bytesize.between?(1, 200)
  end

  def empty_snapshot(version, include_commit_id)
    base = { version: version, history: [], state: {} }
    include_commit_id ? base.merge(commit_id: nil) : base
  end

  def read_context_record(account_id, session_key)
    raw = @redis.get(context_key(account_id, session_key))
    return [0, {}, nil] unless raw.is_a?(String)

    parsed = JSON.parse(raw)
    return [0, {}, nil] unless parsed.is_a?(Hash) && parsed['version'].is_a?(Integer)

    [parsed['version'], Plugent::Assistant::Agent::SessionContext.sanitize(parsed['state']), parsed['commit_id']]
  rescue JSON::ParserError
    [0, {}, nil]
  end

  def encode_entry(role, content, policy_revision: nil)
    text = content.to_s.strip
    return if text.empty?

    payload = { role: role, content: text.slice(0, MAX_ENTRY_CHARS) }
    payload[:policy_revision] = policy_revision if policy_revision.is_a?(Integer)
    JSON.generate(payload)
  end

  def parse_entry(raw, policy_revision: nil)
    parsed = JSON.parse(raw)
    return unless parsed.is_a?(Hash) && %w[user assistant].include?(parsed['role']) && parsed['content'].is_a?(String)
    return if mismatched_entry_policy?(parsed, policy_revision)

    { role: parsed['role'], content: parsed['content'].slice(0, MAX_ENTRY_CHARS) }
  rescue JSON::ParserError
    nil
  end

  def mismatched_entry_policy?(parsed, policy_revision)
    policy_revision.is_a?(Integer) && parsed['policy_revision'] != policy_revision
  end
end
