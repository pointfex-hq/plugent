# frozen_string_literal: true

# GroundedReply asks for disclosure information while composing a photo response.
# Only the turn acceptance script may set the waiting reason for a preview.
class Plugent::Assistant::PreviewConversationState < Plugent::Assistant::ConversationState
  def apply(account_id, conversation_key, handoff_reason, context: {})
    return super if handoff_reason.blank?

    key = self.class.redis_key(account_id, conversation_key)
    disclosed, waiting = @redis.hmget(key, 'disclosed', 'reason')
    { first: disclosed.nil?, waiting_reason: waiting.presence }
  end
end
