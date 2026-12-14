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

  module_function

  def objection(question, language, tone:)
    return unless OBJECTION.match?(question)
    return if refusal?(question)

    limitation = LIMITATION.fetch(language, LIMITATION.fetch('bn'))
    tone == 'friendly' ? "#{EMPATHY.fetch(language, EMPATHY.fetch('bn'))} #{limitation}" : limitation
  end

  def refusal?(question) = REFUSAL.match?(question)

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
