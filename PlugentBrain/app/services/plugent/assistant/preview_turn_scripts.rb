# frozen_string_literal: true

module Plugent::Assistant::PreviewTurnScripts
  RUN_LIMIT = 150.seconds

  # Use the Redis expiry clock for both limits. Observers and workers perform
  # the same transition so a late completion cannot outrun a delayed poll.
  LOAD_TURN = <<~LUA
    local raw = redis.call('GET', KEYS[1])
    local turn = raw and cjson.decode(raw)
    if turn and (turn.status == 'queued' or turn.status == 'running') and turn.minimum_ttl then
      local remaining = redis.call('PTTL', KEYS[1])
      if remaining <= turn.minimum_ttl then
        turn.reason_code = turn.status == 'queued' and 'preview_queue_timeout' or 'preview_worker_timeout'
        turn.status = 'failed'
        turn.text, turn.photo, turn.minimum_ttl, turn.claim_token = nil, nil, nil, nil
        raw = cjson.encode(turn)
        redis.call('SET', KEYS[1], raw, 'KEEPTTL')
      end
    end
  LUA
  READ = "#{LOAD_TURN}return raw".freeze
  CLAIM = LOAD_TURN + <<~LUA
    if not turn or turn.status ~= 'queued' then return false end
    turn.status = 'running'
    turn.text, turn.photo = nil, nil
    turn.claim_token = ARGV[1]
    turn.minimum_ttl = math.max(0, redis.call('PTTL', KEYS[1]) - #{RUN_LIMIT.in_milliseconds})
    redis.call('SET', KEYS[1], cjson.encode(turn), 'KEEPTTL')
    return raw
  LUA
  COMPLETE = LOAD_TURN + <<~LUA
    if not turn or turn.status ~= 'running' or turn.claim_token ~= ARGV[2] then return false end
    return redis.call('SET', KEYS[1], ARGV[1], 'KEEPTTL')
  LUA
  COMPLETE_AND_COMMIT = LOAD_TURN + <<~LUA
    if not turn or turn.status ~= 'running' or turn.claim_token ~= ARGV[10] then return 'rejected' end
    if redis.call('HGET', KEYS[4], 'reason') then return 'stale_context' end
    local cur = 0
    local prev_policy = nil
    local ctx_raw = redis.call('GET', KEYS[3])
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
    if next_policy ~= nil and prev_policy ~= next_policy then
      redis.call('DEL', KEYS[2])
    end
    if ARGV[3] ~= '' and ARGV[4] ~= '' then
      redis.call('RPUSH', KEYS[2], ARGV[3], ARGV[4])
      redis.call('LTRIM', KEYS[2], -tonumber(ARGV[6]), -1)
      redis.call('EXPIRE', KEYS[2], tonumber(ARGV[7]))
    end
    local next_ctx = cjson.encode({ version = cur + 1, state = next_state })
    if ARGV[8] ~= '' then
      redis.call('HSET', KEYS[4], 'reason', ARGV[8], 'disclosed', 'yes')
      redis.call('EXPIRE', KEYS[4], ARGV[9])
    end
    redis.call('SET', KEYS[3], next_ctx, 'EX', tonumber(ARGV[7]))
    redis.call('SET', KEYS[1], ARGV[1], 'KEEPTTL')
    return 'committed'
  LUA
  CANCEL = <<~LUA
    local raw = redis.call('GET', KEYS[1])
    redis.call('SET', KEYS[1], '{"status":"cancelled"}', 'EX', ARGV[1])
    return raw or false
  LUA
end
