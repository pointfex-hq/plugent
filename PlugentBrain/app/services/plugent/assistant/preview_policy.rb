# frozen_string_literal: true

class Plugent::Assistant::PreviewPolicy
  CHANNEL = 'test_chat'
  SUPPRESSED = { outcome: 'suppressed', reason_code: 'assistant_disabled', reply_text: nil,
                 sources: [], cards: [], handoff: nil, trace: nil }.freeze

  def self.photo_matching_disabled?
    ENV['PLUGENT_PHOTO_MATCHING_DISABLED'] == 'true'
  end

  def self.load(account_id:, actor:)
    Plugent::ShopContext.with(account_id: account_id, actor: actor, owner: true) do |account|
      Plugent::Assistant::PreviewIdentity.check_owner!(account, actor.id)
      for_shop(account.id)
    end
  end

  def self.for_shop(account_id)
    new(Plugent::Facts.source::BusinessSetting.find_by(account_id: account_id))
  end

  def self.stale_context(result)
    SUPPRESSED.merge(reason_code: 'stale_context', language: result[:language] || 'en')
  end

  def initialize(settings)
    @settings = settings
  end

  def revision
    @settings&.revision || 0
  end

  def disabled_reason
    return 'environment_disabled' if ENV['PLUGENT_TEST_CHAT_DISABLED'] == 'true'
    return if @settings.nil? || @settings.assistant_flag('assistant_enabled', CHANNEL)

    @settings.assistant_enabled? ? 'channel_disabled' : 'global_disabled'
  end

  def eligible?(expected_revision)
    disabled_reason.nil? && (expected_revision.nil? || revision == expected_revision)
  end

  def present(payload, account_id:, conversation_key:, expected_revision:)
    return payload.merge(SUPPRESSED) unless eligible?(expected_revision)
    return payload.merge(SUPPRESSED, reason_code: 'photo_encoder_unavailable') if payload[:cards].present? && !photo_enabled?
    return payload if %w[would_handoff suppressed].include?(payload[:outcome])

    waiting = Plugent::Assistant::ConversationState.new.waiting_reason(account_id, conversation_key)
    return payload unless waiting

    payload.merge(SUPPRESSED, reason_code: 'waiting_for_human', handoff: { state: 'waiting_for_human', reason: waiting })
  end

  def photo_enabled?
    !self.class.photo_matching_disabled? && eligible?(nil) && @settings&.assistant_channel_overrides&.dig(CHANNEL, 'photo_matching') != false
  end

  def model_enabled?
    @settings&.assistant_flag('model_written_replies', CHANNEL) == true
  end
end
