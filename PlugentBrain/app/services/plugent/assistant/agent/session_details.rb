# frozen_string_literal: true

# Buyer preferences are scoped to accepted state, never used as proof of stock or money.
module Plugent::Assistant::Agent::SessionDetails
  QUANTITY = /\A(?:actually\s+|na\s+|না\s+)?([1-9][0-9]?)\s*(?:units?|pieces?|ta|টা|টি)(?:\s+please)?[.!?]?\z/i

  module_function

  def sanitize(data)
    quantity = data['quantity']
    selected = data['selected_item']
    selected_id = selected['id'] if selected.is_a?(Hash)
    valid_quantity = selected_id.is_a?(Integer) && selected_id.positive? && quantity.is_a?(Integer) && quantity.between?(1, 99)
    {
      'budget' => Plugent::Assistant::Agent::SessionBudget.sanitize(data['budget']),
      'quantity' => (quantity if valid_quantity)
    }
  end

  def capture(state, previous, message)
    Plugent::Assistant::Agent::SessionBudget.capture(state, previous, message)
    state.delete('quantity') if selection_changed?(state, previous)
    return unless state['selected_item'] && previous['pending_clarification'] != 'budget'

    text = message.to_s.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0123456789').strip
    quantity = QUANTITY.match(text)
    state['quantity'] = quantity[1].to_i if quantity
  end

  def prompt_lines(state)
    budget = Plugent::Assistant::Agent::SessionBudget.prompt_line(state['budget'])
    quantity = state['quantity']
    [budget, ("- Requested quantity: #{quantity}. Verify availability." if quantity)].compact
  end

  def selection_changed?(state, previous)
    %w[selected_item selected_variant].any? { |key| state.dig(key, 'id') != previous.dig(key, 'id') }
  end
end
