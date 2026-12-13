# frozen_string_literal: true

module Plugent::Assistant
  class PreviewTurns
    TTL = 30.minutes
    PHOTO_TTL = 5.minutes
    UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
    CLAIM = <<~LUA.freeze
      local raw = redis.call('GET', KEYS[1])
      if not raw then return false end
      local turn = cjson.decode(raw)
      if turn.status ~= 'queued' then return false end
      turn.status = 'running'
      turn.text = nil
      turn.photo = nil
      redis.call('SET', KEYS[1], cjson.encode(turn), 'KEEPTTL')
      return raw
    LUA
    COMPLETE = <<~LUA.freeze
      local raw = redis.call('GET', KEYS[1])
      if not raw or cjson.decode(raw).status ~= 'running' then return false end
      return redis.call('SET', KEYS[1], ARGV[1], 'KEEPTTL')
    LUA
    COMPLETE_AND_COMMIT = <<~LUA
      local raw = redis.call('GET', KEYS[1])
      if not raw or cjson.decode(raw).status ~= 'running' then return 'rejected' end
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
    CANCEL = <<~LUA.freeze
      local raw = redis.call('GET', KEYS[1])
      redis.call('SET', KEYS[1], '{"status":"cancelled"}', 'EX', ARGV[1])
      return raw or false
    LUA

    def initialize(account_id:, actor_id:, redis: Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'),
                                                             password: ENV['REDIS_PASSWORD'].presence), photos: PreviewPhotoPayloads.new)
      @account_id = account_id
      @actor_id = actor_id
      @redis = redis
      @photos = photos
    end

    def create(request_id:, preview_session_id:, text:, photo: nil, policy_revision: nil)
      id = valid_id(request_id, 'request_id')
      session_key = preview_session_id ? verify_session(preview_session_id) : SecureRandom.uuid
      digest_input = photo ? "#{text}\0#{Digest::SHA256.hexdigest(photo)}" : text
      digest = OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, digest_input)
      row = { turn_id: id, request_id: id, status: 'queued', session_key: session_key,
              preview_session_id: preview_session_id || verifier.generate([@account_id, @actor_id, session_key], expires_in: TTL),
              policy_revision: policy_revision, text: photo ? '' : text, digest: digest }
      if photo
        row[:photo] = true
        @photos.set(photo_key(row), text, photo, PHOTO_TTL)
      end
      inserted = @redis.set(key(id), JSON.generate(row), nx: true, ex: (photo ? PHOTO_TTL : TTL).to_i)
      begin
        stored = read(id)
      rescue Plugent::RequestError
        @photos.delete(photo_key(row)) if photo && !inserted
        raise
      end
      @photos.delete(photo_key(row)) if photo && !inserted && (stored[:status] != 'queued' || stored[:digest] != digest)
      unless stored.fetch(:digest) == digest && (!preview_session_id || stored.fetch(:session_key) == session_key)
        raise Plugent::RequestError.new(:conflict, 'request_conflict', ['request_id'])
      end

      public_data(stored)
    end

    def show(id)
      row = read(valid_id(id, 'turn_id'))
      row = yield(row) if block_given? && row[:status] == 'completed'
      public_data(row)
    end

    def claim(id)
      raw = @redis.eval(CLAIM, keys: [key(id)])
      JSON.parse(raw, symbolize_names: true) if raw
    end

    def complete(id, row, result, status: 'completed')
      payload = row.except(:text, :photo).merge(result, status: status)
      @redis.eval(COMPLETE, keys: [key(id)], argv: [JSON.generate(payload)])
    end

    def complete_with_memory(id, row, result, memory:, memory_proposal:)
      return complete(id, row, result) unless memory_proposal.is_a?(Hash)

      session_key = "preview:#{row.fetch(:session_key)}"
      payload = row.except(:text, :photo).merge(result, status: 'completed')
      argv = [JSON.generate(payload)] + memory.commit_argv(memory_proposal, expected_version: memory_proposal[:expected_version])
      keys = [key(id), memory.history_key(@account_id, session_key), memory.context_key(@account_id, session_key)]
      keys << ConversationState.redis_key(@account_id, session_key)
      argv << (result[:outcome] == 'would_handoff' ? result.fetch(:reason_code) : '') << ConversationState::CONTEXT_TTL
      outcome = @redis.eval(COMPLETE_AND_COMMIT, keys: keys, argv: argv)
      return complete(id, row, stale_turn_payload(result)) if outcome == 'stale_context'

      outcome == 'committed'
    end

    def cancel(id)
      raw = @redis.eval(CANCEL, keys: [key(valid_id(id, 'turn_id'))], argv: [PHOTO_TTL.to_i])
      return unless raw

      row = JSON.parse(raw, symbolize_names: true)
      @photos.delete(photo_key(row)) if row[:photo] == true
    end

    def take_photo(row)
      # Older snapshots may contain an encrypted photo in the primary Redis row.
      # Those bytes are never decrypted by the upgraded worker.
      @photos.take(photo_key(row)) if row[:photo] == true
    end

    private

    def public_data(row)
      row.except(:text, :photo, :digest, :session_key, :policy_revision)
    end

    def stale_turn_payload(result)
      Plugent::Assistant::PreviewPolicy::SUPPRESSED.merge(
        reason_code: 'stale_context',
        language: result[:language] || 'en'
      )
    end

    def read(id)
      value = @redis.get(key(id))
      raise Plugent::RequestError.new(:not_found, 'turn_not_found', []) unless value

      row = JSON.parse(value, symbolize_names: true)
      raise Plugent::RequestError.new(:not_found, 'turn_not_found', []) if row[:status] == 'cancelled'

      row
    end

    def valid_id(id, field)
      return id.downcase if id.is_a?(String) && UUID.match?(id)

      raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', [field])
    end

    def verify_session(token)
      data = verifier.verified(token) if token.is_a?(String) && token.bytesize <= 600
      return data[2] if data.is_a?(Array) && data.take(2) == [@account_id, @actor_id] && UUID.match?(data[2].to_s)

      raise Plugent::RequestError.new(:not_found, 'turn_not_found', ['preview_session_id'])
    end

    def verifier
      Rails.application.message_verifier('plugent_test_chat')
    end

    def photo_key(row)
      "#{key(row.fetch(:turn_id))}:payload:#{row.fetch(:digest)}"
    end

    def key(id)
      "plugent:test_chat:#{@account_id}:#{@actor_id}:#{id}"
    end
  end
end
