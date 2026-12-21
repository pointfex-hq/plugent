# frozen_string_literal: true

class Plugent::PreviewTurnJob < ApplicationJob
  queue_as :default

  def perform(account_id, actor_id, turn_id, server_turn_id)
    return if server_turn_id.blank?

    actor = User.uncached { User.find(actor_id) }
    policy = Plugent::Assistant::PreviewPolicy.load(account_id: account_id, actor: actor)
    store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor_id)
    row = store.claim(turn_id, server_turn_id: server_turn_id)
    return unless row

    process_claimed_turn(store, account_id, actor, policy, row)
  rescue ActiveRecord::RecordNotFound, Plugent::ShopContext::MissingMembership,
         Plugent::ShopContext::WriteDenied, Plugent::ShopContext::DeletionPending
    store.complete(turn_id, row, { reason_code: 'owner_required' }, status: 'failed') if row
  rescue StandardError => e
    raise unless row

    Rails.logger.warn(event: 'plugent_preview_failed', turn_id: turn_id, error_class: e.class.name)
    store.complete(turn_id, row, { reason_code: 'preview_unavailable' }, status: 'failed')
  end

  private

  def process_claimed_turn(store, account_id, actor, policy, row)
    turn_id = row.fetch(:turn_id)
    conversation = "preview:#{row.fetch(:session_key)}"
    photo = store.take_photo(row)
    expected_revision = row[:policy_revision] || policy.revision
    return store.complete(turn_id, row, Plugent::Assistant::PreviewPolicy::SUPPRESSED) unless policy_allows?(policy, expected_revision, row)

    payload, proposal = execute_turn(
      account_id: account_id, actor: actor, row: row.merge(policy_revision: expected_revision),
      photo: photo, conversation: conversation
    )
    final_payload = eligible_result(payload, account_id, actor, conversation, expected_revision)
    return unless accept_turn(store, row, final_payload, proposal, account_id, actor)
    return if row[:minimized] || final_payload[:outcome] == 'suppressed'

    Plugent::KnowledgeGapCapture.record(
      account_id: account_id, actor: actor, message: row[:text],
      reason: final_payload[:reason_code], missing_topics: final_payload[:missing_topics]
    )
  end

  def accept_turn(store, row, payload, proposal, account_id, actor)
    id = row.fetch(:turn_id)
    deps = Array(payload[:evidence_dependencies])
    unless payload[:outcome] == 'answer' && deps.any?
      committed = complete_turn(store, id, row, payload, proposal)
      record_preview_turn(account_id, actor, row, payload) if committed
      return committed
    end

    context = Plugent::AssistantContext.for_owner_preview(account_id: account_id, actor: actor)
    committed = false
    admitted = Plugent::Assistant::Agent::EvidenceRechecker.new.admit(context: context, sources: payload[:sources], dependencies: deps) do
      committed = complete_turn(store, id, row, payload, proposal)
    end
    if admitted
      record_preview_turn(account_id, actor, row, payload) if committed
      return committed
    end

    store.complete(id, row, Plugent::Assistant::PreviewPolicy::SUPPRESSED.merge(reason_code: 'stale_evidence'))
    false
  end

  def complete_turn(store, turn_id, row, payload, proposal)
    return false if row[:claim_token] && !store.current_claim?(turn_id, row[:claim_token])

    accepted = if proposal && payload[:outcome] != 'suppressed'
      store.complete_with_memory(
        turn_id, row, payload,
        memory: Plugent::Assistant::ConversationMemory.new,
        memory_proposal: proposal
      )
    else
      store.complete(turn_id, row, payload)
    end
    !!accepted
  end

  def record_preview_turn(account_id, actor, row, payload)
    Plugent::Assistant::PreviewTranscript.record(account_id: account_id, actor: actor, row: row, payload: payload)
  rescue ActiveRecord::ActiveRecordError, PG::Error, Plugent::ShopContext::MissingMembership,
         Plugent::ShopContext::WriteDenied, Plugent::ShopContext::DeletionPending => e
    Rails.logger.warn(event: 'plugent_preview_record_failed', error_class: e.class.name)
  end

  def policy_allows?(policy, expected_revision, row)
    policy.eligible?(expected_revision) && (!row[:photo] || policy.photo_enabled?)
  end

  def execute_turn(account_id:, actor:, row:, photo:, conversation:)
    if row[:photo]
      snapshot = Plugent::Assistant::ConversationMemory.new.read_snapshot(
        account_id: account_id, session_key: conversation, policy_revision: row[:policy_revision]
      )
      result = run_photo_turn(account_id: account_id, actor: actor, photo: photo, conversation: conversation)
      proposal = Plugent::Assistant::ConversationMemory.handoff_proposal(snapshot, row[:policy_revision]) if result[:outcome] == 'would_handoff'
      return [result, proposal]
    end

    run_agent_turn(account_id: account_id, actor: actor, row: row, conversation: conversation)
  end

  def run_agent_turn(account_id:, actor:, row:, conversation:)
    state = Plugent::Assistant::ConversationState.new
    waiting_reason = state.waiting_reason(account_id, conversation)
    return [waiting_payload(waiting_reason), nil] if waiting_reason

    budget = Plugent::Assistant::ReplyBudget.new
    rate_limit = budget.rate(account_id, "preview-owner:#{actor.id}")
    # Only a validated local handoff bypasses the customer cap. A budget outage stays closed.
    local = row[:local_reply]
    bypass = rate_limit == 'customer_rate_limited' && local&.fetch(:outcome) == 'would_handoff'
    return [rate_limited_payload(rate_limit, row.fetch(:text)), nil] if rate_limit && !bypass
    return local_turn(account_id, conversation, row, format_agent_payload(local)) if local

    run_model(account_id, actor, row, conversation, budget)
  end

  def local_turn(account_id, conversation, row, result)
    return [result, nil] unless result[:outcome] == 'would_handoff'

    revision = row[:policy_revision]
    memory = Plugent::Assistant::ConversationMemory
    snapshot = memory.new.read_snapshot(account_id: account_id, session_key: conversation, policy_revision: revision)
    [result, memory.handoff_proposal(snapshot, revision)]
  end

  def run_model(account_id, actor, row, conversation, budget)
    context = Plugent::AssistantContext.for_owner_preview(account_id: account_id, actor: actor)
    call_args = {
      context: context, session_key: conversation, message: row.fetch(:text),
      persist: false, policy_revision: row[:policy_revision], turn_id: row.fetch(:server_turn_id)
    }
    result = Plugent::Assistant::AgentRuntime.new(budget: budget).call(**call_args, **dispatch_options(account_id, actor.id, row))
    [format_agent_payload(result), result[:memory_proposal]]
  end

  def dispatch_options(account_id, actor_id, row)
    options = row.slice(:expected_generation, :claim_token).compact
    return options unless row[:claim_token]

    store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor_id)
    lock_key = Plugent::Assistant::PreviewSessionCoordinator.lock_key(
      account_id: account_id, actor_id: actor_id, session_key: row.fetch(:session_key)
    )
    identity = Plugent::Assistant::PreviewIdentity.new(account_id: account_id, actor_id: actor_id)
    guard = -> { identity.authorized? && store.current_claim?(row[:turn_id], row[:claim_token]) }
    options.merge(session_lock_key: lock_key, dispatch_guard: guard)
  end

  def format_agent_payload(result)
    deps = Array(result[:evidence_dependencies])
    topics = Array(result[:missing_topics])
    {
      outcome: result.fetch(:outcome),
      reason_code: result.fetch(:reason_code),
      language: result.fetch(:language),
      reply_text: result[:reply_text],
      sources: Array(result[:sources]),
      evidence_dependencies: (deps if deps.any?),
      missing_topics: (topics if topics.any?),
      handoff: result[:handoff],
      cards: [],
      trace: Plugent::Assistant::PreviewDiagnostics.trace(result[:trace])
    }.compact
  end

  def waiting_payload(reason)
    {
      outcome: 'suppressed',
      reason_code: 'waiting_for_human',
      language: 'en',
      reply_text: nil,
      sources: [],
      handoff: { state: 'waiting_for_human', reason: reason },
      cards: [],
      trace: nil
    }
  end

  def rate_limited_payload(reason_code, text)
    language = Plugent::Assistant::Interpreter.language_for(text) || 'en'
    {
      outcome: 'safe_fallback',
      reason_code: reason_code,
      language: language,
      reply_text: Plugent::Assistant::GroundedReply::RATE_LIMIT_REPLY.fetch(language),
      sources: [],
      handoff: nil,
      cards: [],
      trace: nil
    }
  end

  def run_photo_turn(account_id:, actor:, photo:, conversation:)
    caption = photo&.fetch(:text).to_s
    message = caption.presence || 'Photo match'
    state = Plugent::Assistant::PreviewConversationState.new
    result = Plugent::Assistant::GroundedReply.new(account_id: account_id, actor: actor, state: state).call(
      message: message, customer_key: "preview-owner:#{actor.id}", conversation_key: conversation,
      model_replies: false, tailored_replies: false, open_questions: false
    ) do |language|
      image = photo&.fetch(:bytes)
      if image
        Plugent::Assistant::PhotoMatches.new(account_id: account_id, actor: actor).call(image, language: language, text: caption)
      else
        { outcome: 'clarify', reason_code: 'photo_expired', reply_text: Plugent::Assistant::PhotoMatches::REPLIES.fetch(language).last, sources: [] }
      end
    end
    result.slice(:outcome, :reason_code, :language, :reply_text, :sources, :handoff, :cards).merge(trace: nil)
  end

  def eligible_result(payload, account_id, actor, conversation, revision)
    policy = Plugent::Assistant::PreviewPolicy.load(account_id: account_id, actor: actor)
    policy.present(payload, account_id: account_id, conversation_key: conversation, expected_revision: revision)
  end
end
