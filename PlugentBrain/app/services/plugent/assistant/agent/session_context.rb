# frozen_string_literal: true

class Plugent::Assistant::Agent::SessionContext
  MAX_CANDIDATES = 3
  CLARIFY_REASONS = {
    'clarify_item' => 'item',
    'clarify_variant' => 'variant',
    'clarify_location' => 'location',
    'clarify_budget' => 'budget',
    'clarify_preference' => 'preference'
  }.freeze

  def self.sanitize(raw)
    return {} unless raw.is_a?(Hash)

    data = raw.deep_stringify_keys
    {
      'cart' => sanitize_cart(data['cart']),
      'selected_item' => sanitize_item(data['selected_item']),
      'selected_variant' => sanitize_variant(data['selected_variant']),
      'candidate_items' => sanitize_candidates(data['candidate_items']),
      'pending_clarification' => (data['pending_clarification'] if CLARIFY_REASONS.value?(data['pending_clarification'])),
      'language' => sanitize_language(data['language']),
      'preferred_language' => sanitize_language(data['preferred_language']),
      'policy_revision' => data['policy_revision'].is_a?(Integer) ? data['policy_revision'] : nil
    }.merge(Plugent::Assistant::Agent::SessionDetails.sanitize(data)).compact
  end

  def self.sanitize_cart(lines)
    return unless lines.is_a?(Array) && lines.size.between?(1, 5)

    lines.map do |line|
      return unless line.is_a?(Hash) && positive_int?(line['item_id'])
      return unless line['variant_id'].nil? || positive_int?(line['variant_id'])
      return unless positive_int?(line['quantity']) && line['quantity'] <= 99

      line.slice('item_id', 'variant_id', 'quantity').compact
    end
  end

  def self.prompt_section(state)
    clean = sanitize(state)
    lines = build_prompt_lines(clean)
    return if lines.empty?

    (['Accepted session context (references only; always call read tools for current prices, stock, and fees):'] + lines).join("\n")
  end

  def self.build_prompt_lines(clean)
    [
      ("- Last quoted cart, in displayed order: #{clean['cart'].to_json}" if clean['cart']),
      selected_item_line(clean['selected_item']),
      selected_variant_line(clean['selected_variant']),
      candidates_line(clean),
      clean['pending_clarification'] ? "- Pending clarification: #{clean['pending_clarification']}" : nil,
      clean['language'] ? "- Recent customer language: #{clean['language']}" : nil
    ].compact + Plugent::Assistant::Agent::SessionDetails.prompt_lines(clean)
  end

  def self.selected_item_line(item)
    return unless item

    sku = item['sku'].present? ? ", sku=#{item['sku']}" : ''
    "- Selected product: item_id=#{item['id']}, name=#{item['name']}#{sku}"
  end

  def self.selected_variant_line(variant)
    return unless variant

    "- Selected variant: variant_id=#{variant['id']}, item_id=#{variant['item_id']}, options=#{variant['options'].to_json}"
  end

  def self.candidates_line(clean)
    return unless clean['candidate_items'].present? && clean['selected_item'].nil?

    "- Recent candidates: #{clean['candidate_items'].map { |c| "#{c['id']}:#{c['name']}" }.join(', ')}"
  end

  def self.sanitize_item(item)
    return unless item.is_a?(Hash)

    data = item.stringify_keys
    id = data['id']
    name = data['name'].to_s.strip
    return unless id.is_a?(Integer) && id.positive? && name.present?

    { 'id' => id, 'name' => name.slice(0, 120), 'sku' => data['sku'].to_s.strip.slice(0, 60).presence }.compact
  end

  def self.sanitize_variant(variant)
    return unless variant.is_a?(Hash)

    data = variant.stringify_keys
    options = data['options'].is_a?(Hash) ? Plugent::CatalogueFields.public_variant_options(data['options'].stringify_keys) : {}
    return unless positive_int?(data['id']) && positive_int?(data['item_id']) && options.any?

    { 'id' => data['id'], 'item_id' => data['item_id'], 'options' => options }
  end

  def self.positive_int?(value)
    value.is_a?(Integer) && value.positive?
  end

  def self.sanitize_candidates(list)
    items = Array(list).filter_map { |entry| sanitize_item(entry) }.uniq { |entry| entry['id'] }.first(MAX_CANDIDATES)
    items.presence
  end

  def self.sanitize_language(value)
    value if Plugent::Assistant::PreviewText::LANGUAGES.include?(value)
  end

  private_class_method :build_prompt_lines, :selected_item_line, :selected_variant_line, :candidates_line,
                       :positive_int?, :sanitize_candidates, :sanitize_language
end
