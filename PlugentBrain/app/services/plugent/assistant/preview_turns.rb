# frozen_string_literal: true

class Plugent::Assistant::PreviewTurns
  include Plugent::Assistant::PreviewTurnAdmission

  UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i
  TRANSIENT_FIELDS = %i[text photo minimum_ttl claim_token local_reply minimized].freeze
  PRIVATE_FIELDS = %i[
    input_digest local_reply minimized server_turn_id text photo minimum_ttl claim_token digest session_key policy_revision expected_generation
    evidence_dependencies memory_commit_id missing_topics preview_text previous_id
  ].freeze
  Scripts = Plugent::Assistant::PreviewTurnScripts

  def initialize(account_id:, actor_id:, redis: Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'),
                                                          password: ENV['REDIS_PASSWORD'].presence),
                 photos: Plugent::Assistant::PreviewPhotoPayloads.new)
    @account_id = account_id
    @actor_id = actor_id
    @keys = Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor_id)
    @redis = redis
    @photos = photos
  end

  def create(request_id:, preview_session_id:, text:, photo: nil, **options)
    id = valid_id(request_id, 'request_id')
    session_key = preview_session_id ? verify_session(preview_session_id) : @keys.new_session
    prior = replacement_arguments(options[:replacement], photo, preview_session_id)
    row = build_turn(id, session_key, preview_session_id, options[:policy_revision])
    row.merge!(Plugent::Assistant::PreviewReplacement.prepare(text, photo, prior, &method(:published_codes)))
    stored = insert_turn(row, photo, prior: prior)
    verify_replay!(stored, row.fetch(:digest), session_key, preview_session_id)
    yield(id, row.fetch(:server_turn_id)) if block_given? && stored[:server_turn_id] == row[:server_turn_id] && stored[:status] == 'queued'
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

  def claim(id, server_turn_id: nil)
    id = valid_id(id, 'turn_id')
    pending = read(id)
    return unless pending[:status] == 'queued'

    token = SecureRandom.uuid
    keys = [key(id), active_key(pending.fetch(:session_key))]
    raw = @redis.eval(Scripts::CLAIM, keys: keys, argv: [token, server_turn_id || pending.fetch(:server_turn_id)])
    return unless raw

    row = JSON.parse(raw, symbolize_names: true)
    verify_row!(row)
    row.merge(claim_token: token)
  rescue Plugent::RequestError
    nil
  end

  def current_claim?(id, token)
    row = read(id)
    row[:status] == 'running' && row[:claim_token] == token && @redis.get(active_key(row[:session_key])) == id
  rescue Plugent::RequestError, Redis::BaseError
    false
  end

  def complete(id, row, result, status: 'completed')
    payload = row.except(*TRANSIENT_FIELDS).merge(result, status: status)
    keys = [key(id), row[:session_key] ? active_key(row[:session_key]) : '']
    preview = status == 'completed' && preview_exchange?(row, result)
    if preview
      pointer = preview_pointer(row.fetch(:session_key))
      keys << pointer
      payload[:previous_id] = @redis.get(pointer)
      payload[:preview_text] = Plugent::Assistant::PreviewInput.agentic(row[:text])[:text]
    end
    @redis.eval(Scripts::COMPLETE, keys: keys, argv: [JSON.generate(payload), row[:claim_token].to_s, preview ? 'agentic' : ''])
  end

  # Links expire with their own turn. A missing or invalid link ends the chain.
  # Neither the private buyer text nor the links are exposed by public_data.
  def previous_preview(row)
    return unless row[:sequence].to_i > 1

    id = @redis.get(preview_pointer(row.fetch(:session_key)))
    exchanges = []
    version = nil
    remaining = 6000
    6.times do |index|
      break unless id && UUID.match?(id)

      prior = read(id)
      break unless prior[:status] == 'completed' && prior[:sequence] == row[:sequence] - index - 1
      break unless prior.slice(:session_key, :policy_revision, :expected_generation) == row.slice(:session_key, :policy_revision, :expected_generation)

      publication = Array(prior[:evidence_dependencies]).find { |dep| dep[:kind] == 'publication_version' }
      current = publication&.fetch(:version, nil)
      break if version && current && version != current

      version ||= current
      exchange = { user: prior[:preview_text].presence }
      if prior[:reason_code] == 'agentic_model_text'
        break unless current.is_a?(Integer)

        exchange[:assistant] = Plugent::Assistant::PreviewInput.agentic(prior[:reply_text].to_s)[:text].presence
      end
      break if exchange.compact.empty?

      remaining -= exchange.values.compact.sum(&:size)
      break if remaining.negative?

      exchanges.unshift(exchange.compact)
      id = prior[:previous_id]
    rescue Plugent::RequestError
      break
    end
    { version: version, exchanges: exchanges } if exchanges.any?
  rescue Redis::BaseError
    nil
  end

  def complete_with_memory(id, row, result, memory:, memory_proposal:)
    return complete(id, row, result) unless memory_proposal.is_a?(Hash)

    session_key = "preview:#{row.fetch(:session_key)}"
    commit_id = SecureRandom.uuid
    payload = row.except(*TRANSIENT_FIELDS).merge(result, status: 'completed', memory_commit_id: commit_id)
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
      next @redis.get(key(turn_id)) if action == :peek

      @redis.eval(Scripts::CANCEL, keys: [key(turn_id), @keys.tombstone(turn_id)], argv: [TTL.to_i])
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

  def preview_exchange?(row, result)
    return false if row[:photo] || row[:text].blank? || row[:session_key].blank?
    return true if result[:reason_code] == 'agentic_model_text'

    Plugent::Assistant::PreviewMode.engine == 'agentic' && result[:outcome] == 'safe_fallback' &&
      result.dig(:trace, :rounds).to_i.positive? &&
      %w[output_truncated invalid_output provider_timeout provider_quota budget_exhausted].include?(result[:reason_code])
  end

  # Resolve only exact public SKUs. Never forward an ambiguous buyer digit span.
  def published_codes(codes)
    context = Plugent::AssistantContext.for_owner_preview(account_id: @account_id, actor: User.find(@actor_id))
    context.with_read_access do |account|
      Plugent::Facts.source::CatalogueItem.visible_to_assistant(account.id).where(normalized_sku: codes)
                    .pluck(:normalized_sku, :id, :name).to_h do |sku, id, name|
        [sku, "[published item_id=#{id} #{name}]"]
      end
    end
  end

  def verify_replay!(stored, digest, session_key, token)
    return if stored.fetch(:digest) == digest && (!token || stored.fetch(:session_key) == session_key)

    raise Plugent::RequestError.new(:conflict, 'request_conflict', ['request_id'])
  end

  def public_data(row)
    data = row.except(*PRIVATE_FIELDS, :quote_preview)
    if row[:status] == 'completed' && Plugent::Assistant::TurnResult.evidence_required?(row)
      publication = Array(row[:evidence_dependencies]).find { |dep| dep[:kind] == 'publication_version' }
      data[:publication_version] = publication[:version] if publication && publication[:version].is_a?(Integer)
      quote = row[:quote_preview]
      if quote && publication && row[:sources].present?
        data[:quote_preview] = quote[:expires_at].to_i > Time.current.to_i ? quote : { state: 'expired' }
      end
    end
    data[:reason_code] = Plugent::Assistant::PreviewDiagnostics.failure(data[:reason_code]) if data[:outcome] == 'safe_fallback' && data[:trace]
    data[:trace] = Plugent::Assistant::PreviewDiagnostics.trace(data[:trace]) if data[:trace]
    data
  end

  def read(id)
    value = @redis.eval(Scripts::READ, keys: [key(id)])
    raise Plugent::RequestError.new(:not_found, 'turn_not_found', []) unless value

    row = JSON.parse(value, symbolize_names: true)
    raise Plugent::RequestError.new(:not_found, 'turn_not_found', []) if row[:status] == 'cancelled'

    verify_row!(row)
    row
  end

  def verify_row!(row)
    return if verify_session(row[:preview_session_id]) == row[:session_key]

    raise Plugent::RequestError.new(:not_found, 'turn_not_found', [])
  end

  def valid_id(id, field) = Coordinator.valid_id(id, field)
  def verify_session(token) = Coordinator.verify_session_token(token, account_id: @account_id, actor_id: @actor_id)
  def photo_key(row) = "#{key(row.fetch(:turn_id))}:payload:#{row.fetch(:digest)}"

  def key_prefix
    @keys.turn_prefix
  end

  def preview_pointer(session)
    "#{@keys.sequence(session)}:last_agentic"
  end

  def active_key(session_key)
    @keys.active(session_key)
  end

  def key(id)
    @keys.turn(id)
  end
end
