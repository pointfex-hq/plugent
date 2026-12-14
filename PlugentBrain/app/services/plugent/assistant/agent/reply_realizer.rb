# frozen_string_literal: true

module Plugent::Assistant::Agent::ReplyRealizer
  PRICE = /\A([^\p{Cc}\p{Cf}]+) — (৳\d+(?:\.\d{2})?)\z/
  WORDING = {
    'en' => ['%<label>s costs %<price>s.', 'I can’t confirm the delivery date.'],
    'banglish' => ['%<label>s-er dam %<price>s.', 'Kobe delivery hobe, confirm korte parchi na.'],
    'bn' => ['%<label>s-এর দাম %<price>s।', 'ডেলিভারির তারিখ নিশ্চিত করতে পারছি না।']
  }.freeze

  module_function

  def delivery_summary(facts, language)
    # The initial composition supports exactly one verified price. Other
    # fact combinations retain the existing GROUNDED format.
    return unless facts.one? && facts.first.claim['kind'] == 'price'

    match = PRICE.match(facts.first.text)
    return unless match

    label, price = match.captures
    return if Plugent::Assistant::Agent::DirectReplyBoundary.seller_claim?(label)

    template, uncertainty = WORDING.fetch(language, WORDING.fetch('en'))
    "#{format(template, label: label, price: price)} #{uncertainty}"
  end
end
