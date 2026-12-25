# frozen_string_literal: true

# Buyer preferences are scoped to accepted state, never used as proof of stock or money.
module Plugent::Assistant::Agent::SessionDetails
  module_function

  def sanitize(data)
    quantity = data['quantity']
    selected = data['selected_item']
    selected_id = selected['id'] if selected.is_a?(Hash)
    valid_quantity = selected_id.is_a?(Integer) && selected_id.positive? && quantity.is_a?(Integer) && quantity.between?(1, 99)
    {
      'delivery_location' => locality(data['delivery_location']),
      'budget' => Plugent::Assistant::Agent::SessionBudget.sanitize(data['budget']),
      'quantity' => (quantity if valid_quantity)
    }
  end

  def prompt_lines(state)
    budget = Plugent::Assistant::Agent::SessionBudget.prompt_line(state['budget'])
    quantity = state['quantity']
    location = state['delivery_location']
    [budget, ("- Buyer delivery locality: #{location}. Look up the current fee." if location),
     ("- Requested quantity: #{quantity}. Verify availability." if quantity)].compact
  end

  def locality(value)
    return unless value.is_a?(String) && value.length <= 60

    normalized = value.unicode_normalize(:nfkc).downcase.strip
    tool = Plugent::Assistant::Tools::GetDeliveryFee
    areas = tool::INSIDE_AREAS + tool::OUTSIDE_AREAS + tool::REVIEW_AREAS + ['inside dhaka', 'outside dhaka']
    return normalized if areas.include?(normalized)

    entries = Rails.root.join('config/plugent_delivery_zones.json')
    return unless entries.file?

    known = JSON.parse(entries.read).fetch('entries', []).any? do |entry|
      Array(entry['aliases']).any? { |name| name.to_s.downcase == normalized }
    end
    normalized if known
  end
end
