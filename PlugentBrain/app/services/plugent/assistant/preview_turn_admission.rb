# frozen_string_literal: true

module Plugent::Assistant::PreviewTurnAdmission
  SCRIPT = <<~LUA
    if redis.call('EXISTS', KEYS[1]) == 1 then return 'existing' end
    local other_id = redis.call('GET', KEYS[2])
    if ARGV[6] ~= '' and other_id ~= ARGV[6] then return 'stale_replacement' end
    local incoming = cjson.decode(ARGV[1])
    if other_id and other_id ~= ARGV[3] then
      local other_key = ARGV[4] .. other_id
      local other_raw = redis.call('GET', other_key)
      if other_raw then
        local ok, other = pcall(cjson.decode, other_raw)
        if ok and type(other) == 'table' and (other.status == 'queued' or other.status == 'running') then
          if not other.minimum_ttl or redis.call('PTTL', other_key) > other.minimum_ttl then
            if ARGV[6] == '' then return 'busy' end
            if other.photo or other.digest ~= ARGV[7] or other.policy_revision ~= incoming.policy_revision then
              return 'stale_replacement'
            end
            redis.call('SET', other_key, cjson.encode({
              turn_id = other.turn_id, status = 'superseded', reason_code = 'superseded',
              digest = other.digest, preview_session_id = other.preview_session_id, session_key = other.session_key
            }), 'KEEPTTL')
          else
            if ARGV[6] ~= '' then return 'stale_replacement' end
            other.reason_code = other.status == 'queued' and 'preview_queue_timeout' or 'preview_worker_timeout'
            other.status, other.text, other.photo, other.minimum_ttl, other.claim_token = 'failed', nil, nil, nil, nil
            redis.call('SET', other_key, cjson.encode(other), 'KEEPTTL')
          end
        elseif ARGV[6] ~= '' then
          return 'stale_replacement'
        end
      elseif ARGV[6] ~= '' then
        return 'stale_replacement'
      end
    end
    incoming.sequence = redis.call('INCR', KEYS[3])
    redis.call('EXPIRE', KEYS[3], ARGV[8])
    redis.call('SET', KEYS[2], ARGV[3], 'EX', tonumber(ARGV[5]))
    redis.call('SET', KEYS[1], cjson.encode(incoming), 'EX', tonumber(ARGV[2]), 'NX')
    return 'inserted'
  LUA
end
