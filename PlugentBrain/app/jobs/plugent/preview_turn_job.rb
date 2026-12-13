# frozen_string_literal: true

class Plugent::PreviewTurnJob < ApplicationJob
  queue_as :default

  def perform(account_id, actor_id, turn_id)
    store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor_id)
    row = store.claim(turn_id)
    return unless row

    process_claimed_turn(store, account_id, actor_id, turn_id, row)
  rescue ActiveRecord::RecordNotFound, Plugent::ShopContext::MissingMembership,
         Plugent::ShopContext::WriteDenied, Plugent::ShopContext::DeletionPending
    store.complete(turn_id, row, { reason_code: 'owner_required' }, status: 'failed') if row
  rescue StandardError => e
    raise unless row

    Rails.logger.warn(event: 'plugent_preview_failed', turn_id: turn_id, error_class: e.class.name)
    store.complete(turn_id, row, { reason_code: 'preview_unavailable' }, status: 'failed')
  end

  private

  def process_claimed_turn(store, account_id, actor_id, turn_id, row)
    actor = User.find(actor_id)
    conversation = "preview:#{row.fetch(:session_key)}"
    photo = store.take_photo(row)
    policy = Plugent::Assistant::PreviewPolicy.load(account_id: account_id, actor: actor)
    expected_revision = row[:policy_revision] || policy.revision
    return store.complete(turn_id, row, Plugent::Assistant::PreviewPolicy::SUPPRESSED) unless policy_allows?(policy, expected_revision, row)

    payload, proposal = execute_turn(
      account_id: account_id, actor: actor, row: row.merge(policy_revision: expected_revision),
      photo: photo, conversation: conversation
    )
    final_payload = eligible_result(payload, account_id, actor, conversation, expected_revision)
    complete_turn(store, turn_id, row, final_payload, proposal)
  end

  def complete_turn(store, turn_id, row, payload, proposal)
    if proposal && payload[:outcome] != 'suppressed'
      store.complete_with_memory(
        turn_id, row, payload,
        memory: Plugent::Assistant::ConversationMemory.new,
        memory_proposal: proposal
      )
    else
      store.complete(turn_id, row, payload)
    end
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

    run_agent_turn(
      account_id: account_id, actor: actor, text: row.fetch(:text),
      conversation: conversation, expected_revision: row[:policy_revision]
    )
  end

  def run_agent_turn(account_id:, actor:, text:, conversation:, expected_revision:)
    state = Plugent::Assistant::ConversationState.new
    waiting_reason = state.waiting_reason(account_id, conversation)
    return [waiting_payload(waiting_reason), nil] if waiting_reason

    budget = Plugent::Assistant::ReplyBudget.new
    rate_limit = budget.rate(account_id, "preview-owner:#{actor.id}")
    return [rate_limited_payload(rate_limit, text), nil] if rate_limit

    context = Plugent::AssistantContext.for_owner_preview(account_id: account_id, actor: actor)
    result = Plugent::Assistant::AgentRuntime.new(budget: budget).call(
      context: context, session_key: conversation, message: text,
      persist: false, policy_revision: expected_revision
    )
    [format_agent_payload(result), result[:memory_proposal]]
  end

  def format_agent_payload(result)
    {
      outcome: result.fetch(:outcome),
      reason_code: result.fetch(:reason_code),
      language: result.fetch(:language),
      reply_text: result[:reply_text],
      sources: Array(result[:sources]),
      handoff: result[:handoff],
      cards: [],
      trace: sanitize_trace(result[:trace])
    }
  end

  def sanitize_trace(trace)
    return unless trace.is_a?(Hash)

    {
      provider: trace[:provider],
      model: trace[:model],
      rounds: trace[:rounds],
      tool_calls: trace[:tool_calls],
      duration_ms: trace[:duration_ms],
      reserved_micro_bdt: trace[:reserved_micro_bdt],
      events: Array(trace[:events]).map do |event|
        event.slice(:type, :round, :tool, :arguments, :status, :error, :result_summary, :duration_ms, :finish_reason, :reason_code)
      end
    }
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
