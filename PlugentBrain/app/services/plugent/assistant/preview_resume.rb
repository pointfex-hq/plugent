# frozen_string_literal: true

module Plugent::Assistant::PreviewResume
  SCRIPT = <<~LUA
    if redis.call('HGET', KEYS[1], 'handoff_turn_id') ~= ARGV[1] then return 0 end
    local id = redis.call('GET', KEYS[2])
    if id then
      local turn_key = ARGV[2] .. id
      local raw = redis.call('GET', turn_key)
      if raw then
        local turn = cjson.decode(raw)
        if turn.status == 'queued' or turn.status == 'running' then
          turn.status, turn.reason_code, turn.text, turn.photo, turn.claim_token, turn.minimum_ttl =
            'superseded', 'owner_resumed', nil, nil, nil, nil
          redis.call('SET', turn_key, cjson.encode(turn), 'KEEPTTL')
        end
      end
      redis.call('DEL', KEYS[2])
    end
    redis.call('HDEL', KEYS[1], 'reason', 'handoff_turn_id')
    redis.call('EXPIRE', KEYS[1], ARGV[3])
    local raw_context = redis.call('GET', KEYS[3])
    if raw_context then
      local state = cjson.decode(raw_context)
      state.version = (state.version or 0) + 1
      state.commit_id = ARGV[4]
      redis.call('SET', KEYS[3], cjson.encode(state), 'KEEPTTL')
    end
    return 1
  LUA
end
