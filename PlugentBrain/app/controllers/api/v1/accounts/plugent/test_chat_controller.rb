# frozen_string_literal: true

class Api::V1::Accounts::Plugent::TestChatController < Api::V1::Accounts::Plugent::BaseController
  def show
    render json: { data: presented_turn(preview_store, params[:id]) }
  end

  def create
    store = preview_store
    body = request_body('request_id', 'preview_session_id', 'text', 'photo')
    policy = current_policy
    turn = store.create(request_id: body['request_id'], preview_session_id: body['preview_session_id'].presence,
                        text: message_text(body), photo: photo_bytes(body['photo'], policy), policy_revision: policy.revision)
    id = turn.fetch(:turn_id)
    ::Plugent::PreviewTurnJob.perform_later(params[:account_id].to_i, current_user.id, id) if turn[:status] == 'queued'
    turn = presented_turn(store, id) if turn[:status] == 'completed'
    render json: { data: turn }, status: :accepted
  end

  def destroy
    preview_store.cancel(params[:id])
    head :no_content
  end

  def usage
    response.headers['Cache-Control'] = 'private, no-store'
    account_id = with_shop(&:id)
    render json: { data: ::Plugent::Assistant::ReplyBudget.new.usage(account_id) }
  end

  private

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
    # Re-read completed retries to check the stored policy revision and session before serialization.
    turn = store.show(id) do |row|
      current_policy.present(row, account_id: params[:account_id].to_i, conversation_key: "preview:#{row.fetch(:session_key)}",
                                  expected_revision: row[:policy_revision])
    end
    return turn if turn[:cards].blank?

    ::Plugent::Assistant::PhotoMatches.new(account_id: params[:account_id].to_i, actor: current_user).refresh(turn)
  end

  def current_policy
    with_shop { |account| ::Plugent::Assistant::PreviewPolicy.for_shop(account.id) }
  end

  def preview_store
    account_id = with_shop(&:id)
    ::Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: current_user.id)
  end
end
