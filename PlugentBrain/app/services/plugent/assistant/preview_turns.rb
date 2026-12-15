# frozen_string_literal: true

class Plugent::Assistant::PreviewTurns
  TTL = 30.minutes
  PHOTO_TTL = 5.minutes
  UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  QUEUE_LIMIT = 60.seconds
  PRIVATE_FIELDS = %i[
    text photo minimum_ttl claim_token digest session_key policy_revision expected_generation
    evidence_dependencies memory_commit_id missing_topics
  ].freeze
  Coordinator = Plugent::Assistant::PreviewSessionCoordinator
  Scripts = Plugent::Assistant::PreviewTurnScripts

  def initialize(account_id:, actor_id:, redis: Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'),
                                                          password: ENV['REDIS_PASSWORD'].presence),
                 photos: Plugent::Assistant::PreviewPhotoPayloads.new)
    @account_id = account_id
    @actor_id = actor_id
    @redis = redis
    @photos = photos
  end

  def create(request_id:, preview_session_id:, text:, photo: nil, **options)
    id = valid_id(request_id, 'request_id')
    session_key = preview_session_id ? verify_session(preview_session_id) : SecureRandom.uuid
    prior = replacement_arguments(options[:replacement], photo, preview_session_id)
    text, digest = Plugent::Assistant::PreviewReplacement.text_and_digest(text, photo, prior)
    generation = Plugent::Assistant::LlmControlStore.new.current.generation
    token = Rails.application.message_verifier('plugent_test_chat').generate([@account_id, @actor_id, session_key], expires_in: TTL)
    row = { expected_generation: generation, turn_id: id, request_id: id, status: 'queued', session_key: session_key,
            preview_session_id: preview_session_id || token,
            policy_revision: options[:policy_revision], text: photo ? '' : text, digest: digest }
    stored = insert_turn(row, text, photo, prior: prior)
    verify_replay!(stored, digest, session_key, preview_session_id)
    public_data(stored)
  rescue Redis::BaseError, ActiveRecord::ActiveRecordError, PG::Error
    raise Plugent::RequestError.new(:service_unavailable, 'preview_unavailable')
  end

  def show(id)
    row = read(valid_id(id, 'turn_id'))
    row = yield(row) if block_given? && row[:status] == 'completed'
    public_data(row)
  rescue Redis::BaseError
    raise Plugent::RequestError.new(:service_unavailable, 'preview_unavailable')
  end

  def claim(id)
    token = SecureRandom.uuid
    raw = @redis.eval(Scripts::CLAIM, keys: [key(id)], argv: [token])
    JSON.parse(raw, symbolize_names: true).merge(claim_token: token) if raw
  end

  def current_claim?(id, token)
    row = read(id)
    row[:status] == 'running' && row[:claim_token] == token
  rescue Plugent::RequestError, Redis::BaseError
    false
  end

  def complete(id, row, result, status: 'completed')
    payload = row.except(:text, :photo, :minimum_ttl, :claim_token).merge(result, status: status)
    keys = [key(id), row[:session_key] ? active_key(row[:session_key]) : '']
    @redis.eval(Scripts::COMPLETE, keys: keys, argv: [JSON.generate(payload), row[:claim_token].to_s])
  end

  def complete_with_memory(id, row, result, memory:, memory_proposal:)
    return complete(id, row, result) unless memory_proposal.is_a?(Hash)

    session_key = "preview:#{row.fetch(:session_key)}"
    commit_id = SecureRandom.uuid
    payload = row.except(:text, :photo, :minimum_ttl, :claim_token).merge(result, status: 'completed', memory_commit_id: commit_id)
    argv = [JSON.generate(payload)] + memory.commit_argv(memory_proposal, expected_version: memory_proposal[:expected_version])
    argv << (result[:outcome] == 'would_handoff' ? result.fetch(:reason_code) : '') << Plugent::Assistant::ConversationState::CONTEXT_TTL
    argv << row[:claim_token].to_s << commit_id
    outcome = @redis.eval(Scripts::COMPLETE_AND_COMMIT, keys: memory_commit_keys(id, row, memory, session_key), argv: argv)
    if outcome == 'stale_context'
      complete(id, row, Plugent::Assistant::PreviewPolicy.stale_context(result))
      return false
    end

    outcome == 'committed'
  end

  def memory_commit_keys(id, row, memory, session_key)
    [
      key(id), memory.history_key(@account_id, session_key), memory.context_key(@account_id, session_key),
      Plugent::Assistant::ConversationState.redis_key(@account_id, session_key), active_key(row.fetch(:session_key))
    ]
  end

  def cancel(id)
    turn_id = valid_id(id, 'turn_id')
    raw = Coordinator.cancel_locked(account_id: @account_id, actor_id: @actor_id) do |action|
      action == :peek ? @redis.get(key(turn_id)) : @redis.eval(Scripts::CANCEL, keys: [key(turn_id)], argv: [PHOTO_TTL.to_i])
    end
    return unless raw

    row = JSON.parse(raw, symbolize_names: true)
    @redis.eval(Scripts::RELEASE_LOCK_FOR_TURN, keys: [active_key(row[:session_key])], argv: [turn_id]) if row[:session_key]
    @photos.delete(photo_key(row)) if row[:photo] == true
  rescue Redis::BaseError, ActiveRecord::ActiveRecordError, PG::Error
    raise Plugent::RequestError.new(:service_unavailable, 'preview_unavailable')
  end

  def resume(preview_session_id:, handoff_turn_id:)
    session = verify_session(preview_session_id)
    conversation = "preview:#{session}"
    keys = [Plugent::Assistant::ConversationState.redis_key(@account_id, conversation), active_key(session),
            Plugent::Assistant::ConversationMemory.new(redis: @redis).context_key(@account_id, conversation)]
    Coordinator.with_preview_session_lock(account_id: @account_id, actor_id: @actor_id, session_key: session) do
      @redis.eval(Plugent::Assistant::PreviewResume::SCRIPT, keys: keys,
                                                             argv: [valid_id(handoff_turn_id, 'handoff_turn_id'), key_prefix, TTL.to_i,
                                                                    SecureRandom.uuid]) == 1
    end
  rescue Redis::BaseError, ActiveRecord::ActiveRecordError, PG::Error
    raise Plugent::RequestError.new(:service_unavailable, 'preview_unavailable')
  end

  def take_photo(row)
    # Older snapshots may contain an encrypted photo in the primary Redis row.
    # Those bytes are never decrypted by the upgraded worker.
    @photos.take(photo_key(row)) if row[:photo] == true
  end

  private

  def insert_turn(row, text, photo, prior: nil)
    ttl = photo ? PHOTO_TTL : TTL
    row[:minimum_ttl] = (ttl - QUEUE_LIMIT).in_milliseconds
    if photo
      row[:photo] = true
      @photos.set(photo_key(row), text, photo, PHOTO_TTL)
    end
    id = row.fetch(:turn_id)
    outcome = admit(row, ttl, prior)
    if %w[busy stale_replacement].include?(outcome)
      @photos.delete(photo_key(row)) if photo
      raise Plugent::RequestError.new(:conflict, 'preview_turn_busy', ['preview_session_id'])
    end
    return read(id) if outcome == 'inserted' || !photo

    read_photo_replay(row)
  end

  def admit(row, ttl, prior)
    id, session = row.values_at(:turn_id, :session_key)
    Coordinator.admit_locked(account_id: @account_id, actor_id: @actor_id, session_key: session, prior: prior) do
      @redis.eval(
        Scripts::INSERT_WITH_LOCK,
        keys: [key(id), active_key(session), "#{key_prefix}sequence:#{Digest::SHA256.hexdigest(session)}"],
        argv: [JSON.generate(row), ttl.to_i, id, key_prefix, Scripts::ACTIVE_LOCK_TTL, prior&.fetch(:id).to_s, prior&.fetch(:digest).to_s, TTL.to_i]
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

  def verify_replay!(stored, digest, session_key, token)
    return if stored.fetch(:digest) == digest && (!token || stored.fetch(:session_key) == session_key)

    raise Plugent::RequestError.new(:conflict, 'request_conflict', ['request_id'])
  end

  def public_data(row)
    data = row.except(*PRIVATE_FIELDS)
    data[:reason_code] = Plugent::Assistant::PreviewDiagnostics.failure(data[:reason_code]) if data[:outcome] == 'safe_fallback' && data[:trace]
    data[:trace] = Plugent::Assistant::PreviewDiagnostics.trace(data[:trace]) if data[:trace]
    data
  end

  def read(id)
    value = @redis.eval(Scripts::READ, keys: [key(id)])
    raise Plugent::RequestError.new(:not_found, 'turn_not_found', []) unless value

    row = JSON.parse(value, symbolize_names: true)
    raise Plugent::RequestError.new(:not_found, 'turn_not_found', []) if row[:status] == 'cancelled'

    row
  end

  def valid_id(id, field) = Coordinator.valid_id(id, field)
  def verify_session(token) = Coordinator.verify_session_token(token, account_id: @account_id, actor_id: @actor_id)
  def photo_key(row) = "#{key(row.fetch(:turn_id))}:payload:#{row.fetch(:digest)}"
  def key_prefix = "plugent:test_chat:#{@account_id}:#{@actor_id}:"
  def active_key(session_key) = "plugent:test_chat:active:#{@account_id}:#{@actor_id}:#{Digest::SHA256.hexdigest(session_key.to_s)}"
  def key(id) = "#{key_prefix}#{id}"
end
