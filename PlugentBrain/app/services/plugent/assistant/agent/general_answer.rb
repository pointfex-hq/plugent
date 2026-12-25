# frozen_string_literal: true

class Plugent::Assistant::Agent::GeneralAnswer
  UNSAFE_CHARS = /[\p{Cf}\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/
  SOCIAL_REQUEST = /
    \A(?:
      hi|hey|hello|helo|hlo|salam|salaam|assalamu\s+alaikum|as[-\s]?salamu\s+alaikum|
      good\s+(?:morning|afternoon|evening|night)|thanks?|thank\s+you|thx|welcome|
      how\s+are\s+you|how\s+is\s+it\s+going|what'?s\s+up|
      kemon\s+(?:achen|acho|aso|asen)|bhalo\s+(?:achen|acho|aso)|valo\s+(?:achen|acho|aso)|
      ki\s+obostha|dhonnobad|shukriya|
      সালাম|আসসালামু\s+আলাইকুম|হ্যালো|হাই|কেমন\s+(?:আছেন|আছো|আছ)|ভালো\s+(?:আছেন|আছো)|
      কি\s+অবস্থা|ধন্যবাদ|শুভ\s+(?:সকাল|বিকাল|সন্ধ্যা|রাত্রি)
    )(?:[,\s!?.।]+(?:
      kemon\s+(?:achen|acho|aso|asen)|how\s+are\s+you|bhalo\s+(?:achen|acho)|
      কেমন\s+(?:আছেন|আছো|আছ)|ভালো\s+(?:আছেন|আছো)|brother|bro|bhai|ভাই|apu|আপু|sir|mam
    ))?[\s!?.।]*\z
  /ix
  CONTINUATION = /\A(?:why|how\s+so|tell\s+me\s+more|explain\s+more|more\s+details|go\s+on|
                      keno|aro\s+(?:bolo|bolun)|কেন|আরও\s+(?:বলুন|বলো|জানতে\s+চাই))[\s!?.।]*\z/ix
  AMBIGUOUS_FRAGMENT = /\A(?:
    (?:xs|s|m|l|xl|xxl)|
    (?:the\s+)?(?:other|same|first|second|next|last|this|that)\s+one|
    (?:black|white|blue|red|green|pink|navy|maroon|grey|gray|kalo|sada|lal|nil)\s*(?:ta|ti|টা|টি)?|
    (?:এটা|ওটা|আরেকটা|অন্যটা)
  )[\s!?.।]*\z/ix
  SELLER_REQUEST = /
    [৳$€£]|
    \b(?:
      prices?|priced|pricing|how\s+much|cost\s+of|delivery|shipping|ship\s+to|fees?|charges?|
      stock\w*|availab\w*|in\s+stock|out\s+of\s+stock|
      discounts?|offers?|promos?|coupons?|vouchers?|clearance|deals?|
      orders?|buy|buying|purchase|reserve\w*|booking|book\s+(?:it|this|that|now|an?)|
      pay|payment|bkash|nagad|cod|cash\s+on\s+delivery|
      refunds?|return\s+policy|exchange\s+policy|warranty|guarantee\w*|
      showroom|branch|address|location|opening\s+hours|closing\s+time|are\s+you\s+open|
      catalogue|catalog|inventory|sku|seller|shop\w*|store|staff|manager|
      do\s+you\s+(?:have|sell|carry|deliver|ship|offer|accept|stock)|
      recommend|suggest|compare|cheaper|budget|under\s+\d|within\s+\d|
      taka|bdt|tk|daam|dam(?:\s+(?:koto|bolo|bolun|janan|holo|hobe|ta|ti|ar)\b|\s*[?.!]*\z)|(?:er|ta|ti)\s+dam|
      koto|ache|ase|nei|nai|pabo|paben|dokan\w*|thikana|
      apnader|tomader|amader|kinbo|kinte|rakhben|rakhen|khola|bondho
    )\b|
    (?<![\p{L}\p{M}])(?:
      (?:দাম|স্টক|ডেলিভারি|চার্জ|ফি|ছাড়|ছাড়|অফার|ডিসকাউন্ট|অর্ডার|রিজার্ভ|পেমেন্ট|বিকাশ|নগদ|
         রিফান্ড|রিটার্ন|এক্সচেঞ্জ|পলিসি|নীতি|দোকান|শোরুম|ঠিকানা|কর্মী|স্টাফ|টাকা|পণ্য)(?:টা|টি|গুলো|ের|র|ে)?|
      কত|আছে|নেই|পাবেন|পাব|পাওয়া|পাওয়া|কিনব|কিনতে|খোলা|বন্ধ|আপনাদের|তোমাদের|আমাদের|সাজেস্ট|রিকমেন্ড
    )(?![\p{L}\p{M}])
  /ix
  # A specific request for seller evidence can involve any kind of item.
  # Do not classify a business from a product noun or a list of industries.
  SPECIFIC_ITEM_CUE = /
    \b(?:(?:is|are|does|do|can|will)\s+your\b|show\s+me|looking\s+for|do\s+you\s+(?:make|provide|carry)|your\s+\S+\s+(?:include|support)|buy|sell)\b|
    \b(?:this|that|these|those|your|the)\s+(?:[\p{L}\p{M}\p{N}-]+\s+){1,6}made\s+of\b|
    \b(?:apnader|dekhao|dekhaw)\b|(?:আপনাদের|দেখান)
  /ix

  def self.admit?(message, history, reply)
    question = normalize(message)
    text = normalize(reply)
    return false unless safe_pair?(question, text)
    return true if social_request?(question)

    resolved_question = resolve_continuation(question, history)
    resolved_question.present? && general_question?(resolved_question)
  end

  def self.normalize(value)
    value.to_s.unicode_normalize(:nfkc).strip
  end

  def self.safe_pair?(question, text)
    question.present? && text.present? && !UNSAFE_CHARS.match?(question) && !UNSAFE_CHARS.match?(text) && !seller_reply?(text)
  end

  def self.social_request?(question)
    SOCIAL_REQUEST.match?(question) && !seller_request?(question)
  end

  def self.resolve_continuation(question, history)
    return question unless CONTINUATION.match?(question)

    prior = Array(history).reverse.find { |entry| entry.respond_to?(:role) && entry.role == 'user' }&.content
    normalize(prior).presence
  end

  def self.general_question?(question)
    return false if AMBIGUOUS_FRAGMENT.match?(question)
    return false if seller_request?(question)
    return false if Plugent::Assistant::Agent::VariantMatcher.extract_skus(question).any?

    question.scan(/[\p{L}\p{M}]+/).size >= 2
  end

  def self.seller_request?(question)
    return true if SELLER_REQUEST.match?(question)
    SPECIFIC_ITEM_CUE.match?(question)
  end

  def self.seller_reply?(text)
    Plugent::Assistant::Agent::DirectReplyBoundary.seller_claim?(text)
  end

  private_class_method :normalize, :safe_pair?, :social_request?, :resolve_continuation,
                       :general_question?, :seller_request?, :seller_reply?
end
