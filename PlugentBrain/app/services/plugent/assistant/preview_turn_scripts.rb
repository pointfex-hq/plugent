# frozen_string_literal: true

module Plugent::Assistant::PreviewTurnScripts
  RUN_LIMIT = 150.seconds
  ACTIVE_LOCK_TTL = 210

  # Use the Redis expiry clock for both limits. Observers and workers perform
  # the same transition so a late completion cannot outrun a delayed poll.
  LOAD_TURN = <<~LUA
    local raw = redis.call('GET', KEYS[1])
    local turn = raw and cjson.decode(raw)
    if turn and (turn.status == 'queued' or turn.status == 'running') and turn.minimum_ttl then
      if redis.call('PTTL', KEYS[1]) <= turn.minimum_ttl then
        turn.reason_code = turn.status == 'queued' and 'preview_queue_timeout' or 'preview_worker_timeout'
        turn.status = 'failed'
        turn.text, turn.photo, turn.minimum_ttl, turn.claim_token = nil, nil, nil, nil
        raw = cjson.encode(turn)
        redis.call('SET', KEYS[1], raw, 'KEEPTTL')
      end
    end
  LUA
  INSERT_WITH_LOCK = <<~LUA
    if redis.call('EXISTS', KEYS[1]) == 1 then return 'existing' end
    local other_id = redis.call('GET', KEYS[2])
    if other_id and other_id ~= ARGV[3] then
      local other_key = ARGV[4] .. other_id
      local other_raw = redis.call('GET', other_key)
      if other_raw then
        local ok, other = pcall(cjson.decode, other_raw)
        if ok and type(other) == 'table' and (other.status == 'queued' or other.status == 'running') then
          if not other.minimum_ttl or redis.call('PTTL', other_key) > other.minimum_ttl then return 'busy' end
          other.reason_code = other.status == 'queued' and 'preview_queue_timeout' or 'preview_worker_timeout'
          other.status, other.text, other.photo, other.minimum_ttl, other.claim_token = 'failed', nil, nil, nil, nil
          redis.call('SET', other_key, cjson.encode(other), 'KEEPTTL')
        end
      end
    end
    redis.call('SET', KEYS[2], ARGV[3], 'EX', tonumber(ARGV[5]))
    redis.call('SET', KEYS[1], ARGV[1], 'EX', tonumber(ARGV[2]), 'NX')
    return 'inserted'
  LUA
  READ = "#{LOAD_TURN}return raw".freeze
  CLAIM = LOAD_TURN + <<~LUA
    if not turn or turn.status ~= 'queued' then return false end
    turn.status, turn.text, turn.photo, turn.claim_token = 'running', nil, nil, ARGV[1]
    turn.minimum_ttl = math.max(0, redis.call('PTTL', KEYS[1]) - #{RUN_LIMIT.in_milliseconds})
    redis.call('SET', KEYS[1], cjson.encode(turn), 'KEEPTTL')
    return raw
  LUA
  COMPLETE = LOAD_TURN + <<~LUA
    if not turn or turn.status ~= 'running' or turn.claim_token ~= ARGV[2] then return false end
    local res = redis.call('SET', KEYS[1], ARGV[1], 'KEEPTTL')
    if KEYS[2] and KEYS[2] ~= '' and redis.call('GET', KEYS[2]) == turn.turn_id then redis.call('DEL', KEYS[2]) end
    return res
  LUA
  COMPLETE_AND_COMMIT = LOAD_TURN + <<~LUA
    if not turn or turn.status ~= 'running' or turn.claim_token ~= ARGV[10] then return 'rejected' end
    if redis.call('HGET', KEYS[4], 'reason') then return 'stale_context' end
    local cur, prev_policy, ctx_raw = 0, nil, redis.call('GET', KEYS[3])
    if ctx_raw then
      local ok, decoded = pcall(cjson.decode, ctx_raw)
      if ok and type(decoded) == 'table' then
        if type(decoded.version) == 'number' then cur = decoded.version end
        if type(decoded.state) == 'table' then prev_policy = decoded.state.policy_revision end
      end
    end
    if ARGV[2] ~= '' and cur ~= tonumber(ARGV[2]) then return 'stale_context' end
    local next_state = cjson.decode(ARGV[5])
    local next_policy = type(next_state) == 'table' and next_state.policy_revision or nil
    if next_policy ~= nil and prev_policy ~= next_policy then redis.call('DEL', KEYS[2]) end
    if ARGV[3] ~= '' and ARGV[4] ~= '' then
      redis.call('RPUSH', KEYS[2], ARGV[3], ARGV[4])
      redis.call('LTRIM', KEYS[2], -tonumber(ARGV[6]), -1)
      redis.call('EXPIRE', KEYS[2], tonumber(ARGV[7]))
    end
    if ARGV[8] ~= '' then
      redis.call('HSET', KEYS[4], 'reason', ARGV[8], 'disclosed', 'yes')
      redis.call('EXPIRE', KEYS[4], ARGV[9])
    end
    redis.call('SET', KEYS[3], cjson.encode({ version = cur + 1, state = next_state }), 'EX', tonumber(ARGV[7]))
    redis.call('SET', KEYS[1], ARGV[1], 'KEEPTTL')
    if KEYS[5] and KEYS[5] ~= '' and redis.call('GET', KEYS[5]) == turn.turn_id then redis.call('DEL', KEYS[5]) end
    return 'committed'
  LUA
  CANCEL = <<~LUA
    local raw = redis.call('GET', KEYS[1])
    redis.call('SET', KEYS[1], '{"status":"cancelled"}', 'EX', ARGV[1])
    return raw or false
  LUA
  RELEASE_LOCK_FOR_TURN = <<~LUA
    if redis.call('GET', KEYS[1]) == ARGV[1] then redis.call('DEL', KEYS[1]) end
    return 1
  LUA
end
