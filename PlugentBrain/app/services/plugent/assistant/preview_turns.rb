# frozen_string_literal: true

module Plugent::Assistant
  class PreviewTurns
    TTL = 30.minutes
    UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
    CLAIM = <<~LUA.freeze
      local raw = redis.call('GET', KEYS[1])
      if not raw then return false end
      local turn = cjson.decode(raw)
      if turn.status ~= 'queued' then return false end
      turn.status = 'running'
      turn.text = nil
      redis.call('SET', KEYS[1], cjson.encode(turn), 'KEEPTTL')
      return raw
    LUA

    def initialize(account_id:, actor_id:, redis: Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'),
                                                             password: ENV['REDIS_PASSWORD'].presence))
      @account_id = account_id
      @actor_id = actor_id
      @redis = redis
    end

    def create(request_id:, preview_session_id:, text:)
      id = valid_id(request_id, 'request_id')
      session_key = preview_session_id ? verify_session(preview_session_id) : SecureRandom.uuid
      digest = OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, text)
      row = { turn_id: id, request_id: id, status: 'queued', session_key: session_key,
              preview_session_id: preview_session_id || verifier.generate([@account_id, @actor_id, session_key], expires_in: TTL),
              text: text, digest: digest }
      @redis.set(key(id), JSON.generate(row), nx: true, ex: TTL.to_i)
      stored = read(id)
      unless stored.fetch(:digest) == digest && (!preview_session_id || stored.fetch(:session_key) == session_key)
        raise Plugent::RequestError.new(:conflict, 'request_conflict', ['request_id'])
      end

      public_data(stored)
    end

    def show(id)
      public_data(read(valid_id(id, 'turn_id')))
    end

    def claim(id)
      raw = @redis.eval(CLAIM, keys: [key(id)])
      JSON.parse(raw, symbolize_names: true) if raw
    end

    def complete(id, row, result, status: 'completed')
      payload = row.except(:text).merge(result, status: status)
      @redis.set(key(id), JSON.generate(payload), xx: true, keepttl: true)
    end

    private

    def public_data(row)
      row.except(:text, :digest, :session_key)
    end

    def read(id)
      value = @redis.get(key(id))
      raise Plugent::RequestError.new(:not_found, 'turn_not_found', []) unless value

      JSON.parse(value, symbolize_names: true)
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

    def key(id)
      "plugent:test_chat:#{@account_id}:#{@actor_id}:#{id}"
    end
  end
end
