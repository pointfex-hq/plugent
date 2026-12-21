# frozen_string_literal: true

# A bounded, owner-only recording projection of accepted Test Chat output.
# It is not the accepted shopping memory or an external delivery receipt.
class Plugent::Assistant::PreviewTranscript
  RESULT_FIELDS = %i[outcome reason_code language reply_text sources evidence_dependencies handoff].freeze
  HISTORY_LIMIT = 100

  def self.enabled?
    ENV['PLUGENT_DURABLE_PREVIEW_RECORDING'] == 'true'
  end

  def self.record(account_id:, actor:, row:, payload:)
    return unless enabled? && !row[:minimized] && payload[:outcome] != 'suppressed'

    Plugent::ShopContext.with(account_id: account_id, actor: actor, write: true) do |account|
      Plugent::Assistant::PreviewIdentity.check_owner!(account, actor.id)
      # The transcript contains buyer text; never emit SQL binds to application logs.
      Plugent::PreviewTranscriptTurn.logger.silence(Logger::INFO) do
        Plugent::PreviewTranscriptTurn.create_or_find_by!(
          account_id: account.id, actor_id: actor.id, turn_id: row.fetch(:turn_id)
        ) do |turn|
          turn.session_key = row.fetch(:session_key)
          turn.sequence = row.fetch(:sequence)
          turn.message = row.fetch(:text)
          turn.result = payload.slice(*RESULT_FIELDS)
          turn.policy_revision = row[:policy_revision]
        end
      end
    end
  end

  def self.history(account_id:, actor:)
    return [] unless enabled?

    Plugent::ShopContext.with(account_id: account_id, actor: actor) do |account|
      Plugent::Assistant::PreviewIdentity.check_owner!(account, actor.id)
      Plugent::PreviewTranscriptTurn.where(account_id: account.id, actor_id: actor.id)
                                    .order(id: :desc).limit(HISTORY_LIMIT).to_a.reverse
    end
  end
end
