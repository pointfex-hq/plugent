# frozen_string_literal: true

module Plugent::Assistant::KnowledgeTopics
  PATTERNS = {
    'opening' => /\b(?:opening|hours|close[ds]?|open|kholen|khole|bondho)\b|খোলা|বন্ধ/i,
    'payment' => /\b(?:cod|payment|advance|cash on delivery|bkash)\b|পেমেন্ট|অগ্রিম|ক্যাশ|বিকাশ/i,
    'return' => /\b(?:exchange|returns?|refund|ferot|bodol)\b|বদল|ফেরত|রিফান্ড/i,
    'warranty' => /\b(?:warrant(?:y|ies)|guarantee|warranti)\b|ও[য়য়]ারেন্টি|গ্যারান্টি/i,
    'service coverage' => /\b(?:service area|coverage|repair area)\b|কোন এলাকা|সার্ভিস এলাকা/i
  }.freeze
  OFFER_REQUEST = /
    \b(?:offers?|discounts?|promotions?|coupon|promo|price\s+(?:drop|change|rise)|discounted|chhar|kom(?:e|be)?\s+(?:dam|daam))\b |
    অফার|ছ[াড়ড়]+|মূল্যছাড়|দাম\s*(?:কমবে|বাড়বে|বদলেছে) |
    (?:\beid\b|ঈদ).{0,32}(?:price|dam|দাম|মূল্য)
  /ix
  SUBJECTS = {
    eid: /\beid\b|ঈদ/i, puja: /\bpuja\b|পূজা/i, new_year: /new year|নববর্ষ/i,
    seasonal: /\bwinter\b|শীত/i, first_visit: /first[ -](?:time|visit|appointment)|প্রথম\s*(?:ভিজিট|অ্যাপয়েন্টমেন্ট)/i
  }.freeze

  def self.matches_topic?(question, topic)
    PATTERNS[topic]&.match?(question)
  end

  def self.relevant?(record, topic)
    return true unless topic

    text = [record['title'], record['body'], *record['aliases']].compact.join(' ')
    matches_topic?(text, topic)
  end

  def self.offer?(question)
    OFFER_REQUEST.match?(question)
  end

  def self.same_offer_subject?(question, record)
    source = [record.title, record.body, *record.aliases].join(' ')
    return false unless offer?(source)

    requested = SUBJECTS.select { |_name, regex| regex.match?(question) }.keys
    return true if requested.empty?

    requested.any? { |name| SUBJECTS.fetch(name).match?(source) }
  end
end
