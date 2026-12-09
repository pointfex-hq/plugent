# frozen_string_literal: true

module Plugent
  class PreviewTurnJob < ApplicationJob
    queue_as :default

    def perform(account_id, actor_id, turn_id)
      store = Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor_id)
      row = store.claim(turn_id)
      return unless row

      actor = User.find(actor_id)
      conversation = "preview:#{row.fetch(:session_key)}"
      result = Assistant::GroundedReply.new(account_id: account_id, actor: actor).call(
        message: row.fetch(:text), customer_key: "preview-owner:#{actor_id}", conversation_key: conversation
      )
      store.complete(turn_id, row, result.slice(:outcome, :reason_code, :language, :reply_text, :sources, :handoff))
    rescue ActiveRecord::RecordNotFound, ShopContext::MissingMembership, ShopContext::WriteDenied
      store.complete(turn_id, row, { reason_code: 'owner_required' }, status: 'failed') if row
    rescue StandardError => e
      raise unless row

      Rails.logger.warn(event: 'plugent_preview_failed', turn_id: turn_id, error_class: e.class.name)
      store.complete(turn_id, row, { reason_code: 'preview_unavailable' }, status: 'failed')
    end
  end
end
