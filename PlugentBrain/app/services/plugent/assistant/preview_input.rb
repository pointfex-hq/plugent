# frozen_string_literal: true

# Owner preview has no use for delivery addresses or payment credentials. A minimized fragment is still untrusted buyer input.
module Plugent::Assistant::PreviewInput
  Fee = Plugent::Assistant::Tools::GetDeliveryFee
  AREAS = (Fee::INSIDE_AREAS + Fee::OUTSIDE_AREAS + Fee::REVIEW_AREAS).freeze
  SIZES = %w[XS S M L XL XXL XXXL].freeze
  CREDENTIAL = /\b(?:pass[\s_-]?(?:word|code|phrase|key)|pwd|otp|(?<!safety\s)pin|cvv|secret|api[ _-]?key|bearer|token|
                nid|passport|card\s*(?:no|number)|national\s+id)\b|
                \b(?:sk|pk)-[\w-]{12,}|card\s*[:=]|
                \b(?:one[\s-]*time|verification|sms|security|sign[\s-]*in|login|auth(?:entication)?|access|recovery|backup)
                  [\s-]*(?:code|password|pin)|
                \b(?:2fa|mfa|totp|o[\s.-]*t[\s.-]*p)\b|(?:লগইন|ভেরিফিকেশন|নিরাপত্তা|একবারের)\s*কোড|
                পাসওয়া?র্ড|পাসওয়ার্ড|পাসকোড|ও\s*টি\s*পি|পিন(?=\s|[:=০-৯0-9]|$)|জাতীয়\s*পরিচয়|এনআইডি/ix
  PRODUCT_CODE = /\b(?:product|item|sku|model|colou?r|style|promo|coupon|discount)\s+code\b|(?:পণ্য|কালার|রঙ|মডেল)\s+কোড/i
  PRIVATE_CODE = /(?:\bcode\b|কোড)\s*(?:is\b|হলো|হল|[:=#]|\p{Nd})/iu
  IDENTIFIER = /\b(?:otp|pin|cvv|nid)(?=\p{Nd})|\b(?:my\s+name\s+is|full\s+name|date\s+of\s+birth|dob)\b|আমার\s+নাম|জন্ম\s*তারিখ/iu
  AMBIGUOUS = /\b(?:not|except|or|without|no|instead\s+of|noy)\b|না\b|নয়|অথবা/iu
  ADDRESS = /\b(?:address(?!\s+label\b)|house|flat|apartment|postcode|zip\s*code|street|lane|road|block(?!\s+print\b)|plot|holding)\b|
             বাসা\s*(?:নং|নম্বর|\#|[০-৯0-9])|ঠিকানা|রোড|বাড়ি\s*নং|ফ্ল্যাট|নং\s*(?:বাসা|গলি|বাড়ি)/ix
  CONTACT = %r{@|(?:\p{Nd}[\s.()/\p{Pd}]*){9,}|\b(?:mobile|phone|whatsapp)\s*[:=+\d]|ফোন\s*(?:নং|নম্বর|[:০-৯0-9])}iu
  SAFE_QUESTION = {
    'en' => 'Please share only the product option or delivery area, without personal or payment details.',
    'bn' => 'ব্যক্তিগত বা পেমেন্টের তথ্য বাদ দিয়ে শুধু পণ্যের অপশন বা ডেলিভারির এলাকা বলুন।',
    'banglish' => 'Personal ba payment details chara shudhu product option ba delivery area bolun.'
  }.freeze

  module_function

  def prepare(text, correction: nil, &resolve_skus)
    return { text: '' } if text.empty?

    return agentic(text, &resolve_skus) if Plugent::Assistant::PreviewMode.engine == 'agentic'

    normalized = text.unicode_normalize(:nfkc).gsub(/\p{Cf}/, '')
    language = Plugent::Assistant::Interpreter.language_for(text) || 'en'
    limits = Plugent::Assistant::Agent::Limits.from_env
    safety = Plugent::Assistant::Agent::SafetyPolicy.check(message: normalized, language: language, limits: limits)
    return local(safety) if local_only?(safety)
    return { text: text } unless sensitive?(normalized)
    return local(safety) if safety

    minimize(normalized, language, correction)
  end

  # Remove only self-contained contact spans. Never extract a guessed product
  # or locality from a credential, payment proof or unstructured address.
  CONTACT_SPAN = %r{[^\s@]+@[^\s@]+|\+?\p{Nd}(?:[\s.()/\p{Pd}]*\p{Nd}){8,}}u
  PAYMENT_REFERENCE = /(?:[:=#]\s*\p{Nd}{5,}|\b(?=[\p{L}\p{Nd}]*\p{Nd})(?=[\p{L}\p{Nd}]*\p{L})[\p{L}\p{Nd}]{6,}\b)/u

  # Proof labels are distinct from statements about having paid. Only remove
  # self-contained references. Ambiguous proofs and credentials stay local.
  PROOF_LABEL = /(?:\b(?:trx|txn)\b|(?:trx|txn|transaction)[\s_-]*(?:id|ref(?:erence)?|no\b|number|code|[:=#])|
                    payment\s+(?:proof|screenshot|receipt|ref)|ট্রানজেকশন)/ix
  REFERENCE_SPAN = /(?:\b(?:transaction|txn|trx)[\s_-]*(?:id|ref(?:erence)?|number|code)|ট্রানজেকশন\s*আইডি)
                    \s*[:=#]?\s*[\p{L}\p{Nd}][\p{L}\p{Nd}_-]{4,}(?=\s*[,;!?।]|\s*$)/ix

  # Ambiguous nouns alone are not credentials or numbered addresses.
  SECRET_VALUE = /(?:\b(?:pin|token|secret)\b|পিন)(?:\s*[:=#]|\s+(?:is\b|হলো|হল)|\s*[\p{Pd}]?\s*\p{Nd}|\s+\S{12,}|\s+\S*[\p{Nd}_])/iu
  ADDRESS_VALUE = /(?:#{ADDRESS})(?:\s*[:=#]|\s+(?:is\b|হলো|হল)|\s*(?:no\.?|number|নং)?\s*[\p{Pd}]?\s*\p{Nd})|
                   \p{Nd}+\s+(?:[\p{L}\p{M}]+\s+){0,3}(?:#{ADDRESS})/ix
  LONG_CODE = /(?<![\p{Nd}+])\p{Nd}{9,80}(?!\p{Nd})/u

  def protected_input?(text)
    return true if IDENTIFIER.match?(text) || SECRET_VALUE.match?(text) || ADDRESS_VALUE.match?(text)

    # Keep strong credential signals even when embedded in a product question.
    credential?(text.gsub(/\b(?:pin|token|secret)\b|পিন(?=\s|[?।]|$)/iu, ' ')) ||
      text.match?(/\b(?:security|verification|login|access|auth|api|recovery|backup)[\s_-]*(?:pin|token|secret)\b/iu)
  end

  def agentic(text)
    normalized = text.unicode_normalize(:nfkc).gsub(/\p{Cf}/, '')
    cleaned = normalized.gsub(REFERENCE_SPAN, '[omitted]')
    proof = PROOF_LABEL.match?(cleaned) ||
            (Plugent::Assistant::Interpreter::PAYMENT.match?(cleaned) && PAYMENT_REFERENCE.match?(cleaned))
    unless proof || protected_input?(normalized)
      return { text: text } if cleaned == normalized && !CONTACT.match?(normalized)

      codes = cleaned.scan(LONG_CODE).uniq
      references = block_given? && codes.any? ? yield(codes) : {}
      cleaned = cleaned.gsub(CONTACT_SPAN) { |value| references.fetch(value, '[omitted]') }.strip
      if cleaned != normalized && !CONTACT.match?(cleaned) && !protected_input?(cleaned) && cleaned.gsub('[omitted]', '').match?(/\p{L}/u)
        return { text: cleaned, minimized: true }
      end
    end
    language = normalized.match?(/\p{Bengali}/) ? 'bn' : 'en'
    local(outcome: 'clarify', reason_code: 'preview_private_input', language: language, sources: [],
          reply_text: SAFE_QUESTION.fetch(language))
  end

  def local_only?(safety)
    safety && (safety[:outcome] == 'would_handoff' || safety[:reason_code] == 'invalid_input')
  end

  def minimize(normalized, language, correction)
    choices = public_choices(normalized, correction) unless credential?(normalized)
    return { text: (choices + ['[omitted]']).join(' '), minimized: true } if choices.present?

    local(outcome: 'clarify', reason_code: 'preview_private_input', language: language, sources: [],
          reply_text: SAFE_QUESTION.fetch(language, SAFE_QUESTION.fetch('bn')))
  end

  def local(result)
    if result[:reason_code] == 'payment_proof'
      result = result.merge(reply_text: Plugent::Assistant::Agent::SafetyPolicy::HUMAN_HANDOFF_REPLIES.fetch(result.fetch(:language)))
    end
    { text: '', minimized: true, local_reply: result.merge(trace: { rounds: 0, attempts: 0, tool_calls: 0 }) }
  end

  def credential?(text)
    CREDENTIAL.match?(text) || PRIVATE_CODE.match?(text.gsub(PRODUCT_CODE, ''))
  end

  def sensitive?(text)
    credential?(text) || IDENTIFIER.match?(text) || CONTACT.match?(text) || ADDRESS.match?(text)
  end

  def choice_words(text)
    text.split.reject { |token| token.include?('@') }.join(' ').scan(/[\p{L}\p{M}]+/u)
  end

  def public_choices(text, correction)
    return if AMBIGUOUS.match?(text)

    words = choice_words(text)
    areas = words.select { |word| AREAS.include?(word.downcase) }.uniq
    sizes = words & SIZES
    return if areas.many?
    return sizes + areas unless sizes.many?
    return if correction.blank?

    sizes = choice_words(correction) & SIZES
    return unless sizes.one?

    sizes + areas
  end
end
