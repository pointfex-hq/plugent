# frozen_string_literal: true

module Plugent::KnowledgeText
  BREAK = /
    \r?\n+ | [;•▪◦]+ | (?<!no\.)(?<=[.!?।])(?=\s|\z) |
    \s+(?=(?:\(?[0-9০-৯]{1,2}[.)]|[-*])\s+)
  /ix
  MARKER = /\A(?:\(?[0-9০-৯]{1,2}[.)]|[-*•▪◦])(?:\s+|\z)/
  TOPICS = 'price|policy|offer|discount|delivery|warranty|exchange|return|dam|delivery charge|দাম|নীতি|অফার|ছাড়|ডেলিভারি|ওয়ারেন্টি|বদল'
  TOPIC_BREAK = /(?:,\s*|\s+(?:and|ar|plus|আর|এবং)\s+)(?=(?:#{TOPICS})\b\s*[:=]?)/i
  PERSONAL = /
    [\w.+-]+@[\w.-]+\.[a-z]{2,} | (?:\+?880|0)1[3-9][\s\d()\-]{8,} |
    (?<!\d)\+\d(?:[\s()\-]*\d){8,14}(?!\d) |
    (?<!\d)(?:\(\d{3}\)\s*|\d{3}[ -])\d{3}[ -]\d{4}(?!\d) |
    \b(?:address|flat|apartment|house\s*(?:no\.?|number)|road\s*(?:no\.?|number)|basha|bari|thikana)\s*[:#]?\s* |
    \b\d+\s+(?:[[:alpha:]]+\s+){1,4}(?:street|road|ave(?:nue)?|lane)\b |
    ঠিকানা|বাড়ি\s*নং|বাসা\s*নং|ফ্ল্যাট|(?:রোড|সড়ক)\s*নং
  /ix
  PRIVATE = /
    \b(?:supplier|wholesale|cost|margin|profit|private|password|secret|purchase\s+price|buying\s+price|vendor\s+rate|
    paikari|kroy\s*mullo|kena\s*dam|kenar\s*dam|lav|labh|khoroch|jogandar|sorborahkari)\b |
    সরবরাহকারী|সাপ্লায়ার|সাপ্লায়ার|পাইকারি|ক্র(?:য\p{M}*|য়)মূল্য|কেনা\s*দাম|কেনার\s*দাম|লাভ|মুনাফা|মার্জিন|খরচ|ব্যক্তিগত|পাসওয়ার্ড
  /ix
  OFFER = /\b(?:offers?|discounts?|promotions?|sale ends|eid deal|chhar)\b|অফার|ছ[াড়ড়]+/i
  AMOUNT = /(?:\b(?:price|dam|stock|bdt|tk)\b|দাম|মূল্য|স্টক|৳)/i
  NUMBER = /
    [0-9০-৯]+(?:[.,][0-9০-৯]+)*(?:\s?k)? |
    \b(?:one|two|three|four|five|six|seven|eight|nine|ten|hundred|thousand|hajar|sho)\b | একশ|দুইশ|তিনশ|চারশ|পাঁচশ|সাতশ|হাজার
  /ix
  DATE = %r{
    [0-9০-৯]{1,4}(?:[-/][0-9০-৯]{1,2}){1,2} | \b(?:next\s+)?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b |
    (?:আগামী\s*)?(?:শুক্রবার|শনিবার|রবিবার|সোমবার|মঙ্গলবার|বুধবার|বৃহস্পতিবার) | ঈদের\s*(?:আগে|পরে)
  }ix

  # Flag deadlines for explicit owner entry. Never infer an instant from prose.
  DEADLINE = %r{
    (?<!\d)(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4})(?!\d) |
    \b(?:until|through|expires?|ending|ends?|today\s+only|this\s+week(?:end)?|valid\s+(?:to|till)|till)\b(?!\s+\d{1,2}(?::\d{2}|\s*[ap]m)\b) |
    (?<!\d:\d\d\s)পর্যন্ত|মেয়াদ|মেয়াদ|শুধু\s*আজ|শেষ\s*তারিখ
  }ix

  DURATION = /
    \b(?:next|for|only)\s+(?:the\s+next\s+)?(?:\d+|[[:alpha:]]+)\s*[- ]?
    (?:minutes?|hours?|hrs?|days?|weeks?|months?|years?)\b |
    \b(?:\d+|[[:alpha:]]+)[ -](?:minutes?|hours?|days?|weeks?|months?)\s+only\b |
    (?:আগামী|পরবর্তী)\s*(?:\d+|[[:alpha:]\p{M}]+)\s*(?:মিনিট|ঘণ্টা|ঘন্টা|দিন|সপ্তাহ|মাস)
  /ix

  # Relative schedules cannot safely be stored as permanent answers. Treat
  # promotional benefits as bounded even if their duration is left implicit.
  MONTHS = Regexp.union((Date::MONTHNAMES + Date::ABBR_MONTHNAMES).compact.map(&:downcase) +
                       %w[জানুয়ারি ফেব্রুয়ারি মার্চ এপ্রিল মে জুন জুলাই আগস্ট সেপ্টেম্বর অক্টোবর নভেম্বর ডিসেম্বর])
  MONTH_DATE = /(?<![[:alpha:]])(?:#{MONTHS}\.?\s+\d{1,4}|\d{1,2}(?:st|nd|rd|th)?\s+#{MONTHS})(?![[:alpha:]\d])/
  TEMPORARY = /
    \b(?:today|tomorrow|tonight|midnight|yesterday|weekend\s+only|limited|temporary|temporarily|while\s+supplies\s+last)\b |
    \b(?:this|next|coming|last)\s+(?:week(?:end)?|month|year|season|(?:mon|tues|wednes|thurs|fri|satur|sun)day)\b |
    আজ(?:কে|ই|কের)?(?:\s|[।,.!]|$)|আগামীকাল|পরশু|সাময়িক|সাময়িক|সীমিত|(?:এই|আগামী|আসছে)\s*(?:সপ্তাহ|মাস|বছর|ঈদ)
  /ix
  BENEFIT = /
    (?<![-\w])(?:free(?![-\s]+of\b)|complimentary|giveaway|bonus|cashback|voucher|coupon|waiver|bogo|special\s+price)\b |
    \b(?:buy|spend|order)\b.{0,80}\b(?:get|receive|save)\b |
    বিনামূল্যে|ফ্রি|বোনাস|ক্যাশব্যাক|উপহার|কুপন|ভাউচার
  /ix

  def self.timed?(text)
    normalized = text.unicode_normalize(:nfkc).delete("\u200B\uFEFF").tr('০১২৩৪৫৬৭৮৯', '0-9').squish.downcase
    [OFFER, DEADLINE, DURATION, TEMPORARY, BENEFIT, MONTH_DATE].any? { |pattern| pattern.match?(normalized) }
  end

  def self.items(text)
    text.split(BREAK).flat_map do |section|
      section = section.strip.sub(MARKER, '').strip
      private?(section) ? [section] : section.split(TOPIC_BREAK).map(&:strip)
    end.reject(&:empty?)
  end

  def self.private?(text)
    normalized = text.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0-9')
    PERSONAL.match?(normalized) || PRIVATE.match?(normalized)
  end

  def self.numbers(text)
    text.scan(NUMBER).uniq
  end

  def self.dates(text)
    text.scan(DATE).uniq
  end
end
