# frozen_string_literal: true

module Plugent::Assistant::Agent::SessionBudget
  module_function

  def prompt_line(budget)
    return unless budget

    "- Buyer budget: BDT #{budget.fetch('amount_bdt')}. Scope is unconfirmed. Clarify if delivery or quantity affects fit."
  end

  def capture(state, previous, message)
    digits = message.to_s.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0123456789').strip
    unless previous['pending_clarification'] == 'budget'
      match = digits.match(/\A(?:under|within|budget|below|সর্বোচ্চ|বাজেট)\s*(?:৳|bdt)?\s*([1-9]\d{0,6})(?:\s*(?:bdt|taka|টাকা))?[.!?]?\z/i)
      return unless match

      digits = match[1]
    end
    return unless digits.match?(/\A[1-9][0-9]{0,6}\z/)

    state['budget'] = { 'amount_bdt' => digits.to_i, 'scope' => 'unconfirmed' }
    state['pending_clarification'] = nil if state['pending_clarification'] == 'budget'
  end

  def sanitize(raw)
    return unless raw.is_a?(Hash)

    amount = raw['amount_bdt']
    return unless amount.is_a?(Integer) && amount.between?(1, 9_999_999)

    { 'amount_bdt' => amount, 'scope' => 'unconfirmed' }
  end
end
