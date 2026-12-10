# frozen_string_literal: true

class Api::V1::Accounts::Plugent::TestChatController < Api::V1::Accounts::Plugent::BaseController
  def create
    store = preview_store
    body = request_body('request_id', 'preview_session_id', 'text', 'photo')
    photo = body['photo']
    text = body.fetch('text', '')
    invalid!('text') unless text.is_a?(String) && text.valid_encoding? && text.strip.length <= 2000 && (photo || text.strip.present?)
    policy = current_policy
    if photo && (!policy.photo_enabled? || !::Plugent::Assistant::PhotoEncoder.configured?)
      raise ::Plugent::RequestError.new(:service_unavailable, 'photo_encoder_unavailable')
    end
    bytes = ::Plugent::CatalogueImageBytes.from_upload(photo) if photo
    turn = store.create(request_id: body['request_id'], preview_session_id: body['preview_session_id'].presence, text: text.strip,
                        photo: bytes, policy_revision: policy.revision)
    if turn[:status] == 'queued'
      ::Plugent::PreviewTurnJob.perform_later(params[:account_id].to_i, current_user.id, turn.fetch(:turn_id))
    end
    render json: { data: turn }, status: :accepted
  end

  def show
    turn = preview_store.show(params[:id]) do |row|
      current_policy.present(row, account_id: params[:account_id].to_i, conversation_key: "preview:#{row.fetch(:session_key)}",
                             expected_revision: row[:policy_revision])
    end
    if turn[:cards].present?
      turn = ::Plugent::Assistant::PhotoMatches.new(account_id: params[:account_id].to_i, actor: current_user).refresh(turn)
    end
    render json: { data: turn }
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

  def current_policy
    with_shop { |account| ::Plugent::Assistant::PreviewPolicy.for_shop(account.id) }
  end

  def preview_store
    account_id = with_shop(&:id)
    ::Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: current_user.id)
  end
end
