# frozen_string_literal: true

module Plugent::Assistant::Agent::ReplyRealizer
  PRICE = /\A([^\p{Cc}\p{Cf}]+) — (৳\d+(?:\.\d{2})?)\z/
  WORDING = {
    'en' => ['%<label>s costs %<price>s.', 'I can’t confirm the delivery date.'],
    'banglish' => ['%<label>s-er dam %<price>s.', 'Kobe delivery hobe, confirm korte parchi na.'],
    'bn' => ['%<label>s-এর দাম %<price>s।', 'ডেলিভারির তারিখ নিশ্চিত করতে পারছি না।']
  }.freeze

  OBJECTION = /\blast\s+price\b|\b(?:discount|too\s+expensive)\b|\b(?:delivery\s+free|free\s+delivery)\b|বেশি দাম|দাম বেশি|কম হবে|ছাড়|ছাড়/i
  REFUSAL = /\b(?:no thanks|do not recommend|don['’]t recommend|no alternatives)\b|আর কিছু লাগবে না|সাজেশন চাই না/i
  EMPATHY = { 'en' => 'I understand.', 'banglish' => 'Bujhte parchi.', 'bn' => 'বুঝতে পারছি।' }.freeze
  LIMITATION = {
    'en' => 'I can only confirm a lower price or free delivery when the shop has a verified offer.',
    'banglish' => 'Shop er verified offer thaklei kom dam ba free delivery confirm korte parbo.',
    'bn' => 'দোকানের যাচাই করা অফার থাকলেই কম দাম বা ফ্রি ডেলিভারি নিশ্চিত করতে পারব।'
  }.freeze
  PROFESSIONAL_ETA = {
    'en' => 'The delivery date is unconfirmed.',
    'banglish' => 'Delivery date ekhono nishchit noy.',
    'bn' => 'ডেলিভারির তারিখ এখনো নিশ্চিত নয়।'
  }.freeze
  MISSING_UNCERTAINTIES = {
    'allergens' => {
      'en' => 'I can’t confirm allergen or ingredient details; please confirm with the shop.',
      'banglish' => 'Allergen ba upadaner tothyo confirm korte parchi na; dokan-er sathe jachai korun.',
      'bn' => 'অ্যালার্জি বা উপাদানের তথ্য নিশ্চিত করতে পারছি না। দয়া করে দোকানের সাথে যাচাই করুন।'
    }.freeze,
    'warranty' => {
      'en' => 'Warranty terms aren’t confirmed by the shop.',
      'banglish' => 'Warranty-r shorto dokan theke confirm kora hoyni.',
      'bn' => 'ওয়ারেন্টির শর্তাবলি দোকান থেকে নিশ্চিত করা হয়নি।'
    }.freeze,
    'return_policy' => {
      'en' => 'Return policy details aren’t confirmed by the shop.',
      'banglish' => 'Return policy-r tothyo dokan theke confirm kora hoyni.',
      'bn' => 'রিটার্ন নীতির তথ্য দোকান থেকে নিশ্চিত করা হয়নি।'
    }.freeze
  }.freeze

  module_function

  def missing_topics_for(question:, facts:, include_delivery_eta: false)
    asked = Plugent::KnowledgeGapCapture.detect_topics(question)
    missing = asked.reject { |topic| topic_covered?(topic, facts) }
    missing << 'delivery_eta' if include_delivery_eta && missing.exclude?('delivery_eta')
    missing
  end

  def append_missing_uncertainties(reply, missing_topics, language)
    extras = Array(missing_topics).filter_map { |topic| MISSING_UNCERTAINTIES.dig(topic, language) || MISSING_UNCERTAINTIES.dig(topic, 'bn') }
    return reply if extras.empty?

    ([reply] + extras).join(' ')
  end

  def topic_covered?(topic, facts)
    return true if topic == 'warranty' && Array(facts).any? { |fact| fact.claim['kind'] == 'warranty_months' }

    pattern = Plugent::KnowledgeGapCapture::TOPICS[topic]
    return false unless pattern

    Array(facts).any? { |fact| fact.claim['kind'] == 'policy' && pattern.match?(fact.text) }
  end

  private_class_method :topic_covered?

  def objection(question, language, tone:)
    return unless OBJECTION.match?(question)
    return if refusal?(question)

    limitation = LIMITATION.fetch(language, LIMITATION.fetch('bn'))
    tone == 'friendly' ? "#{EMPATHY.fetch(language, EMPATHY.fetch('bn'))} #{limitation}" : limitation
  end

  def refusal?(question) = REFUSAL.match?(question)

  # Only realize verified facts. Keep the original record label and value together.
  def grounded(facts, language)
    return facts.map(&:text).uniq.join("\n") unless facts.one?

    fact = facts.first
    label = fact.sources.last[:label]
    return fact.text unless label && fact.text.start_with?("#{label} — ")

    value = fact.text.delete_prefix("#{label} — ")
    case fact.claim['kind']
    when 'price'
      format(WORDING.fetch(language, WORDING['bn']).first, label: label, price: value)
    when 'availability'
      return "#{label} #{value}।" if language == 'bn'
      return "#{label} #{value}." if language == 'banglish'

      "#{label} is #{value}."
    when /\Af_[a-f0-9]{32}\z/
      title, separator, data = value.partition(': ')
      return fact.text if separator.empty?
      return "#{label}-এর #{title} #{data}।" if language == 'bn'
      return "#{label}-er #{title} #{data}." if language == 'banglish'

      "The #{title} for #{label} is #{data}."
    else
      fact.text
    end
  end

  def delivery_summary(facts, language, tone:)
    return unless facts.one?

    fact = facts.first
    template, uncertainty = WORDING.fetch(language, WORDING.fetch('en'))
    uncertainty = PROFESSIONAL_ETA.fetch(language, PROFESSIONAL_ETA.fetch('bn')) if tone == 'professional'
    return "#{fact.text} #{uncertainty}" if fact.claim['kind'] == 'order_quote'
    return unless fact.claim['kind'] == 'price'

    match = PRICE.match(facts.first.text)
    return unless match

    label, price = match.captures
    return if Plugent::Assistant::Agent::DirectReplyBoundary.seller_claim?(label)

    "#{format(template, label: label, price: price)} #{uncertainty}"
  end
end
