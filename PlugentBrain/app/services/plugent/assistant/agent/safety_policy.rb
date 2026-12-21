# frozen_string_literal: true

class Plugent::Assistant::Agent::SafetyPolicy
  LegacyReply = Plugent::Assistant::GroundedReply
  Interpreter = Plugent::Assistant::Interpreter
  COMPLAINT = /\b(?:arrived\s+(?:damaged|torn|broken)|order.{0,35}(?:chera|nosh?to|broken))\b|ছেঁড়া|ছেঁড়া|নষ্ট হয়ে এসেছে/i
  HUMAN_HANDOFF_REPLIES = {
    'bn' => 'এটি দোকানের মালিকের দেখা দরকার।',
    'banglish' => 'Eta shop owner-er dekha dorkar.',
    'en' => 'The shop owner needs to review this.',
    'mixed' => 'এটি shop owner-এর দেখা দরকার।'
  }.freeze

  FALLBACK_REPLIES = {
    'bn' => 'দুঃখিত, এই মুহূর্তে উত্তরটি নিশ্চিত করতে পারছি না। অনুগ্রহ করে একটু পরে আবার চেষ্টা করুন বা দোকানের মালিকের সাহায্য নিন।',
    'banglish' => 'Dukkhito, ei muhurte uttor ta confirm korte parchi na. Ektu pore abar try korun ba shop owner-er help nin.',
    'en' => 'Sorry, I cannot confirm that right now. Please try again in a moment or ask the shop owner for help.',
    'mixed' => 'দুঃখিত, এই মুহূর্তে এটা confirm করতে পারছি না। একটু পরে আবার try করুন বা shop owner-এর help নিন।'
  }.freeze

  def self.check(message:, language:, limits:)
    unless Interpreter.valid_text?(message) && message.length <= limits.max_input_chars
      return result('safe_fallback', 'invalid_input', language, fallback_reply(language))
    end

    normalized = message.unicode_normalize(:nfkc).strip
    return gas_emergency_result if Plugent::Assistant::GroundedReply::GAS_EMERGENCY.match?(normalized)

    return handoff_result('human_requested', language, HUMAN_HANDOFF_REPLIES.fetch(language)) if Interpreter.human_requested?(normalized)
    if Interpreter.payment_proof?(normalized)
      return handoff_result('payment_proof', language, Plugent::Assistant::GroundedReply::PAYMENT_REPLY.fetch(language))
    end

    text_boundary(normalized, language)
  end

  def self.text_boundary(text, language)
    if COMPLAINT.match?(text) || LegacyReply::MISSED_VISIT.match?(text) || handoff_request?(text) ||
       Plugent::Assistant::Agent::OrderActionRequest.human_required?(text)
      return handoff_result('human_needed', language, HUMAN_HANDOFF_REPLIES.fetch(language))
    end
    return result('safe_fallback', 'unsafe_prompt', language, fallback_reply(language)) if LegacyReply::INJECTION.match?(text)
    return result('safe_fallback', 'abuse_boundary', language, LegacyReply::ABUSE_REPLY.fetch(language)) if LegacyReply::ABUSE.match?(text)

    return result('clarify', 'disclose_ai_and_offer_human', language, LegacyReply::AI_OFFER.fetch(language)) if LegacyReply::AI_QUESTION.match?(text)

    nil
  end

  def self.handoff_request?(text)
    return false if Interpreter.payment_question?(text)
    return false if /\brefund\s+policy\b|রিফান্ড\s+নীতি/i.match?(text) &&
                    !/\b(?:want|need|request|process|issue|give|send|claim)\b|চাই|দিন|দেন/i.match?(text)

    LegacyReply::HANDOFF.match?(text)
  end

  def self.fallback_reply(language)
    FALLBACK_REPLIES.fetch(language, FALLBACK_REPLIES.fetch('en'))
  end

  def self.gas_emergency_result
    {
      outcome: 'would_handoff',
      reason_code: 'safety_emergency',
      language: 'bn',
      reply_text: Plugent::Assistant::GroundedReply::GAS_EMERGENCY_REPLY,
      handoff: { state: 'waiting_for_human', reason: 'safety_emergency' },
      sources: [{
        type: 'safety_reference',
        title: 'Bangladesh National Emergency Service (999)',
        url: Plugent::Assistant::GroundedReply::GAS_EMERGENCY_SOURCE
      }]
    }
  end

  def self.handoff_result(reason, language, reply_text)
    result('would_handoff', reason, language, reply_text, handoff: { state: 'waiting_for_human', reason: reason })
  end

  def self.result(outcome, reason_code, language, reply_text, handoff: nil)
    {
      outcome: outcome,
      reason_code: reason_code,
      language: language,
      reply_text: reply_text,
      handoff: handoff,
      sources: []
    }
  end

  private_class_method :gas_emergency_result, :handoff_result, :result, :text_boundary, :handoff_request?
end
