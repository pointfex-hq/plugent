# frozen_string_literal: true

# Enforces the seller-evidence contract on zero-tool direct replies.
# Model prose cannot independently establish prices, fees, discounts,
# availability/sizing, shop policies, fulfillment timelines, or commitments.
class Plugent::Assistant::Agent::DirectReplyBoundary
  COMPATIBILITY_ASSERTION = /\b(?:it|this|that)\s+(?:(?:will|can|should|does)\s+)?(?:fits?|holds?)\b|\b(?:is|are)\s+(?:fully\s+)?compatible\b|(?:এটা|এটি|ওটা)\s+ফিট\s+হবে|\b(?:eta|oita)\s+fit\s+hobe\b/i
  HEALTH_SUITABILITY = /\b(?:safe|suitable|effective|approved)\s+for\s+(?:fungal\s+acne|acne|eczema|rosacea|sensitive\s+skin)\b|(?:ব্রণ|একজিমা|সংবেদনশীল\s+ত্বক).{0,30}(?:নিরাপদ|উপযোগী)/i
  TRAIT_UNCERTAINTY = /\A(?:i|we)\s+(?:cannot|can't)\s+(?:confirm|verify)\s+(?:(?:whether|if)\s+)?(?:it|this|that)\s+(?:fits?|is\s+(?:safe|suitable)\s+for\s+(?:fungal\s+acne|acne|eczema|rosacea|sensitive\s+skin))[.!?]?\z/i
  DEICTIC_COMMERCE = /
    \b(?:your|my|our|this|that|these|those|every|each|all|any)\s+(?:[a-z]+\s+){0,2}
    (?:parcel|package|shipment|courier|order|purchase|sale|transaction|payment|
       refund|return|exchange|replacement|warranty|guarantee|receipt|invoice|tracking|
       delivery|shipping|fee|charge|price|cost|discount|voucher|coupon|promo|offer|deal|
       stock|inventory|catalogue|catalog|item|product|garment|merchandise|goods|
       shop|store|showroom|branch|policy|policies|terms|booking|reservation)s?\b|
    \bthe\s+(?:parcel|package|shipment|courier|order|purchase|sale|refund|return|exchange|
               warranty|delivery|shipping|fee|charge|price|discount|offer|stock|inventory|
               item|product|shop|store|showroom|policy|policies)s?\b|
    (?<![\p{L}\p{M}])(?:আপনার|আমাদের|এই|ওই|সব|যেকোনো|প্রতিটি)\s+
    (?:পার্সেল|প্যাকেজ|অর্ডার|কেনা|পণ্য|আইটেম|সাইজ|রঙ|ডেলিভারি|শিপিং|দাম|মূল্য|
       চার্জ|ফি|ডিসকাউন্ট|অফার|ছাড়|ছাড়|রিটার্ন|রিফান্ড|এক্সচেঞ্জ|স্টক|পলিসি|নীতি|দোকান|শোরুম|টাকা|পেমেন্ট)|
    \b(?:apnar|amader|ei|oi|sob|jekono|proti)\s+
    (?:parcel|package|order|product|item|size|color|colour|delivery|shipping|dam|daam|
       price|charge|fee|discount|offer|return|refund|exchange|stock|policy|dokan|showroom|taka|payment)\w*\b
  /ix

  FULFILLMENT_NOUN = /
    \b(?:parcels?|shipments?|couriers?|doorstep|(?:at|to)\s+your\s+door|home\s+(?:delivery|drop[-\s]?off)|
         cash\s+on\s+delivery|cod)\b|
    (?<![\p{L}\p{M}])(?:পার্সেল|প্যাকেজ|কুরিয়ার|কুরিয়ার|ডেলিভারি|শিপিং)(?:টা|টি|গুলো|ের|র|ে)?(?![\p{L}\p{M}])
  /ix
  FULFILLMENT_ACTION = /
    \b(?:packages?|deliver(?:s|ed|ing|y)?|ships?|shipped|shipping|dispatch(?:es|ed|ing)?|
         arrive(?:s|d|ing)?|reach(?:es|ed|ing)?|drop(?:s|ped|ping)?\s+off|send(?:s|ing)?\s+out|
         sent\s+out|hand(?:s|ed|ing)?\s+over|on\s+(?:its|the)\s+way|
         get\s+(?:it|this|that)\s+to\s+you|
         (?:you(?:'ll|\s+will)|it(?:'ll|\s+will|\s+gets?))\s+(?:get|receive|have|reach)\s+(?:it|this|that|them|to\s+you))\b|
    (?:পৌঁছাবে|পৌঁছে\s+যাবে|হাতে\s+পাবেন|পাঠিয়ে\s+দেব|পাঠিয়ে\s+দেব|পাঠানো\s+হবে)|
    \b(?:pouchabe|pouchay|pathabo|hate\s+paben)\b
  /ix
  FULFILLMENT_CUE = /
    \b(?:tomorrow|today|tonight|next\s+(?:day|morning|evening|afternoon)|same[-\s]?day|overnight|
         express|within\s+\d|in\s+\d+\s+(?:hours?|days?|mins?|minutes?)|\d+[-\s]?(?:hour|day)|
         doorstep|door|home|address|dhaka|nationwide|countrywide|worldwide|your|to\s+you|
         parcel|package|order|courier|box|free|complimentary|fee|charge|cost)\b|
    (?:আগামীকাল|কালকে|কাল|আজকে|আজ|ঘণ্টা|ঘন্টা|দিনে|দিন|বাসায়|বাসায়|হাতে|ঠিকানায়|ঠিকানায়)|
    \b(?:kal|kalke|ajke|ghonta|dine|basay|hate)\b
  /ix

  STOCK_EXPLICIT = /
    \b(?:(?:in|out\s+of|low|limited|plenty\s+of|back\s+in|left\s+in|fresh)\s+stock|
         stock\s+(?:is|are|available|limited|low|left|remaining|ready|running|ache|ase|nei|nai|shesh|kom)|
         restock\w*|sold\s+out|sells?\s+out|selling\s+fast|inventory|on\s+hand|
         only\s+(?:a\s+few|\d+|one|two|three|four|five)\s+(?:left|remaining|available)|
         \d+\s+(?:left|available|remaining|pieces?|pcs|units?))\b|
    (?<![\p{L}\p{M}])স্টক(?:টা|টি|ের|ে)?(?![\p{L}\p{M}])
  /ix
  SIZE_COVERAGE = /
    \b(?:every|all|any|each|full)(?:\s+(?:single|possible))?\s+(?:sizes?|colours?|colors?|variants?|shades?)\b|
    \bsizes?\s+(?:xs|s|m|l|xl|xxl)\b|
    \b(?:xs|s|m|l|xl|xxl)\s*(?:to|through|[-–—]|,|and|or)\s*(?:xs|s|m|l|xl|xxl)\b|
    \b(?:extra[-\s]?small|small|medium|large|extra[-\s]?large)\s*(?:to|through|[-–—]|,|\s+(?:and|or))\s*
    (?:extra[-\s]?small|small|medium|large|extra[-\s]?large)\b|
    (?:সব|যেকোনো|প্রতিটি|সবগুলো)\s*(?:সাইজ|রঙ|কালার)|
    (?:পাওয়া\s+(?:যায়|যাবে|যাচ্ছে)|পাওয়া\s+(?:যায়|যাবে|যাচ্ছে)|রেডি\s+আছে)|
    \b(?:sob|jekono|all)\s*(?:size|color|colour)\w*\b|
    \b(?:pawa\s+(?:jay|jabe|jacche)|ready\s+ache)\b
  /ix
  AVAILABILITY_VERB = /\b(?:available|ready|carried|stocked|offered|comes?\s+in|up\s+for\s+grabs|grab\s+it|get\s+it|pick\s+it)\b/i
  AVAILABILITY_CUE = /
    \b(?:sizes?|colours?|colors?|variants?|items?|products?|pieces?|xs|xl|xxl|
         now|today|right\s+now|here|online|stock|order|purchase|delivery|pickup)\b
  /ix

  POLICY_EXPLICIT = /
    \b(?:final\s+sale|non[-\s]?(?:refundable|returnable|exchangeable)|
         no\s+(?:returns?|refunds?|exchanges?|swaps?|take[-\s]?backs?|cancellations?)|
         take[-\s]?backs?|money[-\s]?back|full\s+refund|store\s+credit|yours\s+to\s+keep|
         refunds?|warrant(?:y|ies)|return\s+policy|exchange\s+policy|refund\s+policy|
         cancellation\s+policy|store\s+policy|shop\s+policy)\b|
    \b(?:purchases?|sales?|orders?|transactions?|payments?|clearance|discounted|bought|sold)\b.{0,40}
    \b(?:final|irreversible|binding|cannot\s+be|can't\s+be|won't\s+be|not\s+eligible|brought\s+back)\b|
    (?:রিটার্ন|রিফান্ড|এক্সচেঞ্জ|ওয়ারেন্টি|ওয়ারেন্টি|গ্যারান্টি|মানি\s+ব্যাক)
  /ix
  POLICY_ACTION = /
    \b(?:return\w*|exchange\w*|swap\w*|send\s+(?:\w+\s+)?back|sent\s+back|
         bring\s+(?:\w+\s+)?back|brought\s+back|give\s+(?:\w+\s+)?back|replace\w*|cancel\w*)\b|
    (?:ফেরত|বদলানো|বদলে|ক্যানসেল|বাতিল|পলিসি|নীতি|চূড়ান্ত|চূড়ান্ত)|
    \b(?:ferot|bodlano|bodle|bikri|kinar)\b
  /ix
  POLICY_CUE = /
    \b(?:within|days?|weeks?|hours?|free|easy|hassle|instant|accepted|allowed|eligible|
         cannot|can't|won't|not\s+be|once\s+(?:bought|purchased|paid|ordered|sold|delivered|opened)|
         after\s+(?:purchase|buying|delivery|payment)|purchase|buying|bought|paid|sale|order|
         item|product|receipt|defective|damaged|fit|size|refund|policy|window|no\s+questions|final)\b|
    (?:নেওয়া|নেওয়া|দেওয়া|দেওয়া|যাবে|হবে|হয়\s+না|হয়\s+না|কেনা|বিক্রি|পণ্য|অর্ডার|টাকা|দিন|না)|
    \b(?:hobe|hoy|jabe|neya|final|na|kora|por)\b
  /ix

  PRICING_EXPLICIT = /
    [৳$€£]|\d+\s*%|\b(?:bdt|taka|tk|usd|eur|gbp|bucks|dollars?|euros?|pounds?|rupees?)\b|
    \b(?:prices?|priced|pricing|discounts?|discounted|promos?|promotions?|coupons?|vouchers?|
         clearance|markdowns?|deals?|on\s+sale|half\s+(?:off|price)|buy\s+\d+\s+get\s+\d+|
         (?:save|take|get)\s+(?:\d+|৳|\$|half|extra)|\d+\s+off|
         (?:flash|mega|eid|winter|summer|holiday|weekend|today'?s?|special|limited|exclusive)\s+
         (?:sales?|offers?|deals?|prices?|pricing))\b|
    (?<![\p{L}\p{M}])(?:(?:টাকা|দাম|মূল্য|চার্জ|ফি|ছাড়|ছাড়|ডিসকাউন্ট|অফার|বিনামূল্যে)(?:টা|টি|গুলো|ের|র|ে)?|
       ফ্রি\s*(?:ডেলিভারি|শিপিং|গিফট|রিটার্ন))(?![\p{L}\p{M}])|
    \b(?:daam|dam\s*(?:koto|holo|hobe|\d|kom|beshi))\b
  /ix
  FEE_WORD = /\b(?:costs?|costing|worth|charges?|charged|charging|fees?|pay|paid|paying|payment)\b/i
  FEE_CUE = /
    (?:\d|৳|\$|€|£|\b(?:nothing|zero|extra|no|free|complimentary|tk|bdt|taka|
                        ship\w*|deliver\w*|return\w*|exchange\w*|order\w*|item|product|you|us|it)\b)
  /ix
  FREE_WORD = /\b(?:free|complimentary|waived|zero\s+(?:cost|fee|charge)|no\s+(?:extra\s+)?(?:cost|fee|charge)|for\s+free)\b/i
  FREE_CUE = /
    \b(?:for\s+free|delivery|shipping|ship|return\w*|exchange\w*|gift|sample|pickup|replacement|
         trial|today|now|over|above|with|order|purchase|item|product|to\s+(?:deliver|ship|send|bring))\b
  /ix

  COMMITMENT_AND_CONTACT = %r{
    # Ambiguous references can still promise a pickup, availability or a service.
    \byou(?:'ll|\s+(?:can|may|will|could))\s+(?:come\s+(?:and\s+)?)?
      (?:collect|pick\s+up)\s+(?:it|this|that|them|one)\b|
    \b(?:pick|collect)\s+(?:it|this|that|them|one)\s+(?:up|from)\b|
    \b(?:it|this|that|they)(?:'ll|\s+(?:will|should))\s+
      (?:be\s+(?:there|ready\s+for\s+you|waiting\s+for\s+you)|show\s+up)\b|
    \b(?:i|we)(?:'ll|\s+(?:can|will|could))\s+
      (?:get\s+(?:it|this|that|one|them)\s+ready|put\s+(?:it|this|that|one|them)\s+(?:away|aside)|
         save\s+(?:it|this|that|one|them)\s+for\s+you)\b|
    \b(?:it|this|that|they)\s+(?:comes?\s+with|includes?)\s+(?:\w+\s+){0,3}(?:replacement|coverage|repair)\b|
    \b(?:the|our|this)\s+(?:counter|desk|outlet|stand)\s+(?:opens?|closes?)\b|
    (?:এসে|থেকে)\s+(?:নিয়ে|নিয়ে)\s+যেতে\s+পার(?:বেন|েন)|
    \b(?:eshe|ese|asha|theke)\s+(?:niye|nie)\s+jete\s+parben\b|
    https?://|www\.|@|\b01\d{9}\b|\b\d{7,}\b|
    \b(?:bkash|nagad|rocket|
         shop\s+(?:now|today|with\s+us)|
         order\s+(?:now|today|online|here|it|this|that|korun)|
         book\s+(?:now|it|this|that|korun)|
         buy\s+(?:now|today|it|this|that|from\s+us)|
         visit\s+(?:us|our)|call\s+(?:us|our|now|\+?\d)|
         (?:we|we're|we've|we'll|our\s+(?:shop|store|team|staff|showroom|branch))\s+(?:\w+\s+){0,2}
         (?:have|got|carry|sell|stock|offer|provide|deliver|ship|dispatch|send|drop\s+off|accept|
            reserve|hold|book|set\s+aside|guarantee|promise|confirm|refund|replace|exchange|
            discount|charge|waive|open|close|located)|
         i(?:'ll|'m\s+going\s+to|\s+will|\s+can|\s+promise|\s+guarantee)\s+
         (?:reserve|hold|book|set\s+aside|ship|deliver|dispatch|send|discount|guarantee|promise|
            notify|confirm|arrange|waive|refund|replace|exchange)|
         reserve\w*\s+(?:it|this|that|one|your|for\s+you|an?\s+item|stock|order)|
         set\s+aside|hold\s+(?:it|this|that|one|your|the\s+item)|guarantee\w*|
         promise\w*\s+(?:you|to|delivery|shipping|return|refund|stock|price|tomorrow|quality|authentic)|
         (?:money[-\s]?back|delivery|shipping|price|stock)\s+promise|
         paben|rakhbo|rakhi|dokan\w*|
         amader\s+(?:kache|dokan|product|item|stock|price|dam|delivery|offer|discount|showroom))\b|
    (?<![\p{L}\p{M}])(?:(?:বিকাশ|নগদ|রিজার্ভ|শোরুম|দোকান)(?:টা|টি|ের|র|ে)?|
       রাখব|পাবেন|বুক\s+করুন|অর্ডার\s+করুন|
       আমাদের\s+(?:কাছে|দোকানে|শোরুমে|স্টকে|দাম|ডেলিভারি|অফার|পণ্য))(?![\p{L}\p{M}])
  }ix

  # A published note can describe a policy. It cannot establish transactional facts.
  def self.protected_claim?(text)
    normalized = text.to_s.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0-9')
    pricing_or_promo_claim?(normalized) || availability_claim?(normalized) ||
      (FULFILLMENT_ACTION.match?(normalized) && FULFILLMENT_CUE.match?(normalized)) ||
      /\b(?:order|payment)\s+(?:is\s+)?(?:confirmed|received|paid|dispatched|cancelled|shipped|delivered)\b/i.match?(normalized)
  end

  def self.seller_claim?(text)
    normalized = text.to_s.unicode_normalize(:nfkc).tr('’', "'")
    return true if Plugent::Assistant::Router::SKU.match?(normalized)
    return true if (COMPATIBILITY_ASSERTION.match?(normalized) || HEALTH_SUITABILITY.match?(normalized)) && !TRAIT_UNCERTAINTY.match?(normalized)

    DEICTIC_COMMERCE.match?(normalized) || FULFILLMENT_NOUN.match?(normalized) ||
      protected_claim?(normalized) || policy_claim?(normalized) || COMMITMENT_AND_CONTACT.match?(normalized)
  end

  def self.availability_claim?(text)
    STOCK_EXPLICIT.match?(text) ||
      SIZE_COVERAGE.match?(text) ||
      (AVAILABILITY_VERB.match?(text) && AVAILABILITY_CUE.match?(text))
  end

  def self.policy_claim?(text)
    POLICY_EXPLICIT.match?(text) || (POLICY_ACTION.match?(text) && POLICY_CUE.match?(text))
  end

  def self.pricing_or_promo_claim?(text)
    PRICING_EXPLICIT.match?(text) ||
      (FEE_WORD.match?(text) && FEE_CUE.match?(text)) ||
      (FREE_WORD.match?(text) && FREE_CUE.match?(text))
  end

  private_class_method :availability_claim?, :policy_claim?, :pricing_or_promo_claim?
end
