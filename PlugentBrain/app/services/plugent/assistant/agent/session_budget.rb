# frozen_string_literal: true

module Plugent::Assistant::Agent::SessionBudget
  module_function

  def prompt_line(budget)
    return unless budget

    "- Buyer budget: BDT #{budget.fetch('amount_bdt')}. Scope is unconfirmed. Clarify if delivery or quantity affects fit."
  end

  def sanitize(raw)
    return unless raw.is_a?(Hash)

    amount = raw['amount_bdt']
    return unless amount.is_a?(Integer) && amount.between?(1, 9_999_999)

    { 'amount_bdt' => amount, 'scope' => 'unconfirmed' }
  end
end
