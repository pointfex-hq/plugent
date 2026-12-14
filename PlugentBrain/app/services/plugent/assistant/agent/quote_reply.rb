# frozen_string_literal: true

module Plugent::Assistant::Agent::QuoteReply
  WORDS = {
    'en' => ['Subtotal', 'Delivery', 'Total', 'I can’t confirm the delivery fee yet.'],
    'banglish' => ['Delivery chara', 'Delivery', 'Mot', 'Delivery fee ekhono confirm korte parchi na.'],
    'bn' => ['ডেলিভারি ছাড়া', 'ডেলিভারি ফি', 'মোট', 'ডেলিভারি ফি এখনো নিশ্চিত করতে পারছি না।']
  }.freeze

  module_function

  def render(data, language)
    subtotal, fee, total = data.values_at(:subtotal_bdt, :delivery_fee_bdt, :total_bdt)
    return unless Plugent::Money.valid?(subtotal)
    return unless (fee.nil? && total.nil?) || [fee, total].all? { |amount| Plugent::Money.valid?(amount) }

    words = WORDS.fetch(language, WORDS.fetch('bn'))
    base = "#{words[0]} ৳#{subtotal}."
    total ? "#{base} #{words[1]} ৳#{fee}. #{words[2]} ৳#{total}." : "#{base} #{words[3]}"
  end
end
