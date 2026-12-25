# frozen_string_literal: true

# Buyer preferences are scoped to accepted state, never used as proof of stock or money.
module Plugent::Assistant::Agent::SessionDetails
  QUANTITY = /\A(?:actually\s+|na\s+|না\s+)?([1-9][0-9]?)\s*(?:units?|pieces?|ta|টা|টি)(?:\s+please)?[.!?]?\z/i

  DELIVERY_TO = /\A(?:actually\s+|instead\s+|na\s+|না\s+)?(?:deliver(?:y)?|ship)\s+to\s+(.+?)\s*[.!?]?\z/i

  module_function

  # Only redirect a location clarification for a bare size/quantity quote.
  # This never selects a product, derives a fee or resolves ambiguous areas.
  def missing_quote_item?(message, state)
    return false if state.to_h['selected_item'].present?

    words = message.unicode_normalize(:nfkc).downcase.scan(/[\p{L}\p{M}\p{N}]+/)
    fees = Plugent::Assistant::Tools::GetDeliveryFee
    areas = words & (fees::INSIDE_AREAS + fees::OUTSIDE_AREAS)
    return false unless areas.one? && words.intersect?(%w[total quote মোট দাম])

    remaining = words - areas - %w[total quote মোট দাম ta টা টি pieces units to in e delivery deliver]
    remaining.any? { |word| word.match?(/\A(?:xs|s|m|l|xl|xxl)\z/) } &&
      remaining.all? { |word| word.match?(/\A(?:xs|s|m|l|xl|xxl|[0-9০-৯]+)\z/) }
  end

  def neutral_token?(message)
    text = message.to_s.unicode_normalize(:nfkc).strip.downcase
    text.match?(/\A[0-9০-৯]+\z/) || Plugent::Assistant::Agent::VariantMatcher.extract_skus(text) == [text]
  end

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

  def capture(state, previous, message)
    Plugent::Assistant::Agent::SessionBudget.capture(state, previous, message)
    update_location(state, previous, message)
    state.delete('quantity') if selection_changed?(state, previous)
    return unless state['selected_item'] && previous['pending_clarification'] != 'budget'

    text = message.to_s.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0123456789').strip
    # Combine standalone corrections with a locality or language instruction.
    # Never interpret an arbitrary number from an address or an SKU as quantity.
    clauses = text.split(/[,;।\n]+/).map(&:strip).reject(&:empty?)
    amounts = clauses.filter_map { |clause| QUANTITY.match(clause) }
    return unless amounts.one? && clauses.all? { |clause| correction_clause?(clause) }
    return if state['cart']&.many?

    quantity = amounts.first
    state['quantity'] = quantity[1].to_i
    line = state['cart']&.first
    if line && line['item_id'] == state.dig('selected_item', 'id') && line['variant_id'] == state.dig('selected_variant', 'id')
      state['cart'] = [state['cart'].first.merge('quantity' => state['quantity'])]
    end
  end

  def correction_clause?(clause)
    QUANTITY.match?(clause) || DELIVERY_TO.match?(clause) ||
      clause.match?(/\A(?:reply |speak )?in (?:english|bangla|banglish|bengali)[.!]?\z/i)
  end

  def prompt_lines(state)
    budget = Plugent::Assistant::Agent::SessionBudget.prompt_line(state['budget'])
    quantity = state['quantity']
    location = state['delivery_location']
    [budget, ("- Buyer delivery locality: #{location}. Look up the current fee." if location),
     ("- Requested quantity: #{quantity}. Verify availability." if quantity)].compact
  end

  def update_location(state, previous, message)
    text = message.to_s.unicode_normalize(:nfkc).downcase.strip
    if text.scan(Plugent::Assistant::Agent::QuoteRequest::AREA).uniq.many?
      state.delete('delivery_location')
      return
    end
    clauses = text.split(/[,;।\n]+/).map(&:strip)
    candidates = clauses.filter_map { |part| DELIVERY_TO.match(part) }
    match = DELIVERY_TO.match(text)
    if candidates.one? && clauses.all? { |part| correction_clause?(part.tr('০১২৩৪৫৬৭৮৯', '0123456789')) }
      match = candidates.first
    elsif candidates.any?
      state.delete('delivery_location')
      return
    end
    if locality(message)
      state['delivery_location'] = locality(message)
      return
    end
    return unless match || previous['pending_clarification'] == 'location'

    state['delivery_location'] = locality(match ? match[1] : message)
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

  def selection_changed?(state, previous)
    %w[selected_item selected_variant].any? { |key| state.dig(key, 'id') != previous.dig(key, 'id') }
  end

  def update_selection(state, prev, message, used, observed)
    update_selected_item(state, prev, used, observed)
    update_selected_variant(state, prev, message, used, observed)
  end

  def update_selected_item(state, prev, used, observed)
    item_ids = used.select { |s| s[:kind] == 'catalogue_item' }.pluck(:id).uniq
    if item_ids.many?
      state['selected_item'] = nil
      state['selected_variant'] = nil
      return
    end
    return unless item_ids.one?

    item = observed.fetch(:items, {})[item_ids.first]
    return unless item

    state['selected_item'] = Plugent::Assistant::Agent::SessionContext.sanitize_item(item)
    state['candidate_items'] = nil
    state['selected_variant'] = nil if prev.dig('selected_item', 'id') != item[:id]
  end

  def update_selected_variant(state, prev, message, used, observed)
    if state['selected_item'].nil?
      state['selected_variant'] = nil
      return
    end

    variant_ids = used.select { |s| s[:kind] == 'variant' }.pluck(:id).uniq
    return assign_single_variant(state, variant_ids.first, observed) if variant_ids.one?
    return unless variant_ids.many? || colour_or_size_changed?(prev['selected_variant'], message)

    state['selected_variant'] = nil
  end

  def assign_single_variant(state, variant_id, observed)
    variant = observed.fetch(:variants, {})[variant_id]
    return unless variant.is_a?(Hash)

    item_id = variant[:item_id] || variant['item_id']
    state['selected_variant'] = Plugent::Assistant::Agent::SessionContext.sanitize_variant(variant) if item_id == state.dig('selected_item', 'id')
  end

  def colour_or_size_changed?(prev_variant, message)
    return false unless prev_variant

    !Plugent::Assistant::Agent::VariantMatcher.new(message.to_s).matches_saved_options?(prev_variant['options'])
  end
end
