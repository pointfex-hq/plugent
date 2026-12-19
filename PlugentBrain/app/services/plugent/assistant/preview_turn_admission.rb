# frozen_string_literal: true

module Plugent::Assistant::PreviewTurnAdmission
  TTL = 30.minutes
  PHOTO_TTL = 5.minutes
  QUEUE_LIMIT = 60.seconds
  Coordinator = Plugent::Assistant::PreviewSessionCoordinator

  SCRIPT = <<~LUA
    if redis.call('EXISTS', KEYS[1]) == 1 then return 'existing' end
    if redis.call('EXISTS', KEYS[4], KEYS[5]) > 0 then return 'retired' end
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
            if other.session_key ~= incoming.session_key or other.photo or other.input_digest ~= ARGV[7] or other.policy_revision ~= incoming.policy_revision then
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

  private

  def build_turn(id, session_key, token, revision)
    token ||= Rails.application.message_verifier('plugent_test_chat').generate([@account_id, @actor_id, session_key], expires_in: TTL)
    # Keep the public polling handle stable. Only the server UUID identifies a model attempt.
    { expected_generation: Plugent::Assistant::LlmControlStore.new.current.generation,
      server_turn_id: SecureRandom.uuid, turn_id: id, request_id: id, status: 'queued',
      session_key: session_key, preview_session_id: token, policy_revision: revision }
  end

  def insert_turn(row, photo, prior: nil)
    ttl = photo ? PHOTO_TTL : TTL
    row[:minimum_ttl] = (ttl - QUEUE_LIMIT).in_milliseconds
    if photo
      row[:photo] = true
      @photos.set(photo_key(row), row.fetch(:text), photo, PHOTO_TTL)
      row[:text] = ''
    end
    id = row.fetch(:turn_id)
    outcome = admit(row, ttl, prior)
    reject_admission!(outcome, row, photo) if %w[retired busy stale_replacement].include?(outcome)
    return read(id) if outcome == 'inserted' || !photo

    read_photo_replay(row)
  end

  def reject_admission!(outcome, row, photo)
    @photos.delete(photo_key(row)) if photo
    raise Plugent::RequestError.new(:conflict, 'request_conflict', ['request_id']) if outcome == 'retired'

    raise Plugent::RequestError.new(:conflict, 'preview_turn_busy', ['preview_session_id'])
  end

  def admit(row, ttl, prior)
    id, session = row.values_at(:turn_id, :session_key)
    Coordinator.admit_locked(account_id: @account_id, actor_id: @actor_id, session_key: session, prior: prior) do
      @redis.eval(
        SCRIPT,
        keys: [key(id), active_key(session), @keys.sequence(session), @keys.tombstone(id), @keys.legacy_turn(id)],
        argv: [JSON.generate(row), ttl.to_i, id, key_prefix, Plugent::Assistant::PreviewTurnScripts::ACTIVE_LOCK_TTL, prior&.fetch(:id).to_s,
               prior&.fetch(:digest).to_s, TTL.to_i]
      )
    end
  end

  def replacement_arguments(input, photo, session)
    Plugent::Assistant::PreviewReplacement.parse(input, allowed: session.present? && photo.nil?) do |id|
      valid_id(id, 'replacement.turn_id')
    end
  end

  def read_photo_replay(row)
    stored = read(row.fetch(:turn_id))
    @photos.delete(photo_key(row)) unless stored[:status] == 'queued' && stored[:digest] == row[:digest]
    stored
  rescue Plugent::RequestError
    @photos.delete(photo_key(row))
    raise
  end
end
