# frozen_string_literal: true

class Api::V1::Accounts::Plugent::TestChatController < Api::V1::Accounts::Plugent::BaseController
  def index
    response.headers['Cache-Control'] = 'private, no-store'
    account_id = preview_account_id
    policy = current_policy
    rows = ::Plugent::Assistant::PreviewTranscript.history(account_id: account_id, actor: current_user)
    render json: { data: rows.map { |row| presented_record(row, policy, account_id) } }
  end

  def show
    render json: { data: presented_turn(preview_store, params[:id]) }
  end

  def create
    store = preview_store
    body = request_body('request_id', 'preview_session_id', 'text', 'photo', 'replacement')
    policy = current_policy
    turn = store.create(request_id: body['request_id'], preview_session_id: body['preview_session_id'].presence,
                        text: message_text(body), photo: photo_bytes(body['photo'], policy), policy_revision: policy.revision,
                        replacement: replacement(body)) do |id, server_id|
      ::Plugent::PreviewTurnJob.perform_later(params[:account_id].to_i, current_user.id, id, server_id)
    end
    turn = presented_turn(store, turn.fetch(:turn_id)) if turn[:status] == 'completed'
    render json: { data: turn }, status: :accepted
  end

  def resume
    body = request_body('preview_session_id', 'handoff_turn_id')
    policy = current_policy
    unless policy.eligible?(policy.revision) && preview_store.resume(preview_session_id: body['preview_session_id'],
                                                                     handoff_turn_id: body['handoff_turn_id'])
      raise ::Plugent::RequestError.new(:conflict, 'preview_resume_unavailable')
    end

    head :no_content
  end

  def destroy
    preview_store.cancel(params[:id])
    head :no_content
  end

  def usage
    response.headers['Cache-Control'] = 'private, no-store'
    account_id = preview_account_id
    usage = ::Plugent::Assistant::ReplyBudget.new.usage(account_id)
    enabled = ::Plugent::Assistant::PhotoEncoder.configured? && current_policy.photo_enabled?
    render json: { data: usage.merge(photo_enabled: enabled) }
  end

  private

  def presented_record(record, policy, account_id)
    result = record.result.symbolize_keys
    conversation_key = "preview:#{record.session_key}"
    presented = policy.present(result, account_id: account_id, conversation_key: conversation_key,
                                       expected_revision: record.policy_revision)
    if presented[:outcome] == 'answer' && (Array(presented[:sources]).any? || Array(presented[:evidence_dependencies]).any?)
      context = ::Plugent::AssistantContext.for_owner_preview(account_id: account_id, actor: current_user)
      checker = ::Plugent::Assistant::Agent::EvidenceRechecker.new
      unless checker.valid?(context: context, sources: presented[:sources], dependencies: presented[:evidence_dependencies])
        presented = presented.merge(::Plugent::Assistant::PreviewPolicy::SUPPRESSED, reason_code: 'stale_evidence')
      end
    end
    { turn_id: record.turn_id, status: 'completed', message: record.message }
      .merge(presented.except(:evidence_dependencies))
  end

  def replacement(body)
    input = body['replacement']
    return if input.nil?
    return input if input.is_a?(Hash) && input.keys.sort == %w[previous_text turn_id]

    invalid!('replacement')
  end

  def message_text(body)
    text = body.fetch('text', '')
    invalid!('text') unless text.is_a?(String) && text.valid_encoding?

    text = text.strip
    invalid!('text') if text.length > 2000 || (!body['photo'] && text.empty?)

    text
  end

  def photo_bytes(photo, policy)
    return unless photo

    unless policy.photo_enabled? && ::Plugent::Assistant::PhotoEncoder.configured?
      raise ::Plugent::RequestError.new(:service_unavailable, 'photo_encoder_unavailable')
    end

    ::Plugent::CatalogueImageBytes.from_upload(photo)
  end

  def presented_turn(store, id)
    # Re-read completed turns to recheck policy revision, waiting state, and live PostgreSQL evidence revisions.
    # Residual cross-store gap between PG commit and Redis commit is closed on read for Owner Test Chat;
    # this does not authorize live external buyer delivery.
    turn = store.show(id) do |row|
      conversation_key = "preview:#{row.fetch(:session_key)}"
      presented = current_policy.present(row, account_id: params[:account_id].to_i, conversation_key: conversation_key,
                                              expected_revision: row[:policy_revision])
      recheck_presented_evidence(presented, conversation_key)
    end
    return turn if turn[:cards].blank?

    ::Plugent::Assistant::PhotoMatches.new(account_id: params[:account_id].to_i, actor: current_user).refresh(turn)
  end

  def recheck_presented_evidence(presented, conversation_key)
    has_evidence = Array(presented[:sources]).any? || Array(presented[:evidence_dependencies]).any?
    return presented unless presented[:outcome] == 'answer' && has_evidence

    account_id = params[:account_id].to_i
    context = ::Plugent::AssistantContext.for_owner_preview(account_id: account_id, actor: current_user)
    checker = ::Plugent::Assistant::Agent::EvidenceRechecker.new
    return presented if checker.valid?(context: context, sources: presented[:sources], dependencies: presented[:evidence_dependencies])

    ::Plugent::Assistant::ConversationMemory.new.invalidate_if_current(
      account_id: account_id, session_key: conversation_key, commit_id: presented[:memory_commit_id]
    )
    presented.merge(::Plugent::Assistant::PreviewPolicy::SUPPRESSED, reason_code: 'stale_evidence')
  end

  def current_policy
    ::Plugent::Assistant::PreviewPolicy.load(account_id: params[:account_id], actor: current_user)
  end

  def preview_account_id
    with_shop do |account|
      ::Plugent::Assistant::PreviewIdentity.check_owner!(account, current_user.id)
      account.id
    end
  end

  def preview_store
    account_id = preview_account_id
    ::Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: current_user.id)
  end
end
