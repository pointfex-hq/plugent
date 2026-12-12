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
  PRODUCT_NOUNS = /
    \b(?:panjabis?|punjabis?|shirts?|t[-\s]?shirts?|polos?|sarees?|saris?|kurtis?|kurtas?|
         salwar|kameez|kamiz|dresses?|pants?|trousers?|jeans|jackets?|shoes?|sandals?|
         bags?|watches?|perfumes?|products?|items?|pieces?|garments?|services?)\b|
    (?<![\p{L}\p{M}])(?:
      পাঞ্জাবি|শার্ট|টি[-\s]?শার্ট|পোলো|শাড়ি|শাড়ি|কুর্তি|কামিজ|ড্রেস|প্যান্ট|জ্যাকেট|জুতা|ব্যাগ|ঘড়ি|ঘড়ি|পণ্য|সার্ভিস
    )(?:টা|টি|গুলো|ের|র|ে)?(?![\p{L}\p{M}])
  /ix
  SPECIFIC_ITEM_CUE = /
    \b(?:your|this|that|these|those|the\s+[a-z0-9]+|my|show\s+me|find|looking\s+for|want|need|
         made\s+of|size|xs|s|m|l|xl|xxl|available|have|sell|carry|buy|order)\b|
    \b(?:ei|oi|apnader|dekhao|dekhaw|lagbe|chai|ta|ti)\b|
    (?<![\p{L}\p{M}])(?:এই|ওই|আপনাদের|দেখান|লাগবে|চাই)(?![\p{L}\p{M}])|(?:টা|টি)(?![\p{L}\p{M}])
  /ix
  SELLER_REPLY = %r{
    [৳$€£@]|https?://|www\.|\b01\d{9}\b|\b\d{7,}\b|\d+\s*%|
    \b(?:
      we\s+(?:still\s+)?(?:have|carry|sell|offer|deliver|ship|stock|provide|accept|
        can\s+(?:reserve|hold|book|deliver|ship|offer|send|discount|give))|
      we(?:'ve|\s+have)\s+got|
      our\s+(?:shop|store|showroom|stock|price\w*|delivery|shipping|policy|policies|items?|
        products?|panjabis?|catalogue|catalog|team|staff|offer\w*|discount\w*)|
      i(?:'ll|'m\s+going\s+to|\s+will|\s+can)\s+(?:reserve|hold|book|set\s+aside|ship|deliver|
        send|discount|guarantee|promise|notify|confirm\s+(?:stock|price|availability|order|delivery))|
      reserve\w*|set\s+aside|hold\s+(?:it|this|that|one|your|the\s+item)|guarantee\w*|promise\w*|
      (?:in|out\s+of|limited|low|fresh|new|plenty\s+of|back\s+in)\s+stock|left\s+in\s+stock|
      stock\s+(?:is\s+)?(?:available|limited|low|running\s+out|left|remaining|ready|ache|ase|nei|nai|shesh|kom)|
      restock\w*|sold\s+out|sells?\s+out|selling\s+fast|
      (?:still|currently|now)\s+available|
      available\s+(?:now|today|right\s+now|in\s+all\s+sizes|for\s+(?:order|delivery|purchase|pickup|shipping))|
      only\s+(?:a\s+few|\d+|one|two|three|four|five)\s+(?:left|remaining|available)|
      \d+\s+(?:left|available|remaining|in\s+stock|pieces?|pcs|units?|items?)|
      prices?|priced|pricing|costs?\s*(?:৳|\$|€|£|\d|tk|bdt|taka)|
      free\s+(?:delivery|shipping|gift|return\w*|exchange\w*|sample|today)|
      (?:same|next|fast|express|overnight|zero|24[-\s]?hour|\d+[-\s]?day)[-\s]?(?:day\s+)?(?:delivery|shipping)|
      deliver(?:s|ed|ing)?\s+(?:within|in|to|today|tomorrow|nationwide|worldwide|across|right\s+to|at\s+your)|
      ships?\s+(?:within|in|today|tomorrow|nationwide|worldwide|across|from)|
      delivery\s+(?:fee|charge|cost|is|to|inside|outside|within|takes?|available|guaranteed|across|nationwide)|
      shipping\s+(?:fee|charge|cost|is|to|within|policy|available|guaranteed|nationwide)|
      (?:easy|hassle[-\s]?free|instant|\d+[-\s]?day)\s+(?:returns?|exchanges?)|
      returns?\s+(?:within|accepted|available|guaranteed|policy|window|kora\s+jabe|hobe|are\s+(?:free|easy|accepted|allowed))|
      (?:return|exchange|refund)\s+(?:policy|window|within|available|accepted|guaranteed)|
      money[-\s]?back|full\s+refund|
      discounts?|promos?|coupons?|vouchers?|clearance|
      (?:flash|mega|eid|winter|summer|holiday|today'?s?)\s+sale|sale\s+(?:ends?|starts?|today|now|live)|
      (?:special|limited|exclusive|today'?s?)\s+offers?|buy\s+\d+\s+get\s+\d+|
      shop\s+(?:now|today|with\s+us|our)|
      refunds?|warranty|
      bkash|nagad|cash\s+on\s+delivery|\bcod\b|
      showroom|catalogue|catalog|sku|
      (?:place|confirm|cancel|track|your)\s+orders?|order\s+(?:now|today|online|here|it|this|that|korun)|
      book\s+korun|
      (?:buy|purchase)\s+(?:it|this|that|from\s+us|here|now|today|for)|
      visit\s+(?:us|our\s+(?:shop|store|showroom|website))|call\s+(?:us|our|now|\+?\d)|
      taka|bdt|\btk\b|daam|(?:er|ta|ti)\s+dam|dam\s*(?:koto|holo|hobe|\d|৳|tk|taka|bdt)|
      paben|rakhbo|rakhi|dokan\w*|
      amader\s+(?:kache|dokan|product|item|stock|price|dam|delivery|offer|discount|showroom)
    )\b|
    (?<![\p{L}\p{M}])(?:
      (?:দাম|স্টক|টাকা|ডেলিভারি|চার্জ|ছাড়|ছাড়|অফার|ডিসকাউন্ট|অর্ডার|রিজার্ভ|
         রিফান্ড|রিটার্ন|এক্সচেঞ্জ|বিকাশ|নগদ|শোরুম|দোকান)(?:টা|টি|গুলো|ের|র|ে)?|
      রাখব|পাবেন|মানি\s+ব্যাক|বুক\s+করুন|আমাদের\s+(?:কাছে|দোকানে|পণ্যের|স্টকে|দাম|ডেলিভারি|অফার|শোরুম)
    )(?![\p{L}\p{M}])
  }ix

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
    return false if Plugent::Assistant::Router::SKU.match?(question)

    question.scan(/[\p{L}\p{M}]+/).size >= 2
  end

  def self.seller_request?(question)
    return true if SELLER_REQUEST.match?(question)
    return true if PRODUCT_NOUNS.match?(question) && SPECIFIC_ITEM_CUE.match?(question)

    false
  end

  def self.seller_reply?(text)
    normalized = text.tr('’', "'")
    SELLER_REPLY.match?(normalized) || Plugent::Assistant::Router::SKU.match?(normalized)
  end

  private_class_method :normalize, :safe_pair?, :social_request?, :resolve_continuation,
                       :general_question?, :seller_request?, :seller_reply?
end
