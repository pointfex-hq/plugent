# frozen_string_literal: true

class Api::V1::Accounts::Plugent::TestChatController < Api::V1::Accounts::Plugent::BaseController
  def create
    store = preview_store
    body = request_body('request_id', 'preview_session_id', 'text')
    text = body['text']
    invalid!('text') unless text.is_a?(String) && text.valid_encoding? && text.strip.length.between?(1, 2000)
    turn = store.create(request_id: body['request_id'], preview_session_id: body['preview_session_id'], text: text.strip)
    if turn[:status] == 'queued'
      ::Plugent::PreviewTurnJob.perform_later(params[:account_id].to_i, current_user.id, turn.fetch(:turn_id))
    end
    render json: { data: turn }, status: :accepted
  end

  def show
    render json: { data: preview_store.show(params[:id]) }
  end

  private

  def preview_store
    account_id = with_shop(&:id)
    ::Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: current_user.id)
  end
end
