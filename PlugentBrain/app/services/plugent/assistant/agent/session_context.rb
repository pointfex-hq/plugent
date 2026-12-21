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
  EXPLICIT_ENGLISH = /\b(?:in\s+english|speak\s+english|reply\s+in\s+english|english[-\s]+(?:e|te)\s+(?:bolo|bolun|likho|likhun))\b|
                      ইংরেজিতে\s*(?:বলুন|বলো|লিখুন)/ix
  EXPLICIT_BANGLA = /\b(?:in\s+bangla|in\s+bengali|speak\s+bangla|reply\s+in\s+bangla|bangla(?:y|\s+te)\s+(?:bolo|bolun|likho|likhun))\b|
                     বাংলা[য়য়]\s*(?:বলুন|বলো|লিখুন)/ix
  EXPLICIT_BANGLISH = /\b(?:in\s+banglish|banglish[-\s]+e\s+(?:bolo|bolun|likho|likhun))\b/i

  def self.sanitize(raw)
    return {} unless raw.is_a?(Hash)

    data = raw.deep_stringify_keys
    {
      'cart' => sanitize_cart(data['cart']),
      'selected_item' => sanitize_item(data['selected_item']),
      'selected_variant' => sanitize_variant(data['selected_variant']),
      'candidate_items' => sanitize_candidates(data['candidate_items']),
      'displayed_items' => sanitize_displayed(data['displayed_items']),
      'pending_subject' => Plugent::Assistant::Agent::PendingSubject.sanitize(data['pending_subject']),
      'suspended_cart' => sanitize_cart(data['suspended_cart']),
      'pending_clarification' => (data['pending_clarification'] if CLARIFY_REASONS.value?(data['pending_clarification'])),
      'language' => sanitize_language(data['language']),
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

  def self.next_state(previous:, message:, result:, observed:, policy_revision: nil)
    prev = sanitize(previous)
    pending = Plugent::Assistant::Agent::PendingSubject.capture(message, result, previous: prev)
    return suspend_subject(prev, pending, result[:language], policy_revision) if pending
    return prev unless %w[answer clarify].include?(result[:outcome])

    return base_state({}, result[:language], policy_revision).compact if result[:reason_code] == 'shopping_ended'

    state = base_state(prev, result[:language], policy_revision)

    apply_observed_context(state, prev, message, result, observed || {})
    Plugent::Assistant::Agent::SessionDetails.capture(state, prev, message)
    if observed&.dig(:cart).present? && result[:outcome] == 'answer'
      state['cart'] = sanitize_cart(observed[:cart].map(&:stringify_keys))
      state.delete('suspended_cart')
      state['delivery_location'] = Plugent::Assistant::Agent::SessionDetails.locality(observed[:location]) if observed[:location].present?
      state['quantity'] = state['cart'].first.fetch('quantity') if state['cart']&.one?
      state.delete('quantity') if state['cart']&.many?
    elsif state['cart'] && Plugent::Assistant::Agent::SessionDetails.selection_changed?(state, prev)
      state.delete('cart')
    end
    state.compact
  end

  def self.resolve_language(message, requested, session_state = nil)
    return requested if Plugent::Assistant::Interpreter::LANGUAGES.include?(requested)

    explicit = explicit_language_switch(message)
    return explicit if explicit

    saved = extract_saved_language(session_state)
    return saved if saved && terse_follow_up?(message)

    Plugent::Assistant::Interpreter.language_for(message) || saved || 'en'
  end

  def self.explicit_language_switch(message)
    text = message.to_s.unicode_normalize(:nfkc)
    return 'en' if EXPLICIT_ENGLISH.match?(text) || text.strip.match?(/\Aenglish please[.!]?\z/i)
    return 'bn' if EXPLICIT_BANGLA.match?(text)
    return 'banglish' if EXPLICIT_BANGLISH.match?(text)

    nil
  end

  def self.extract_saved_language(session_state)
    return unless session_state.is_a?(Hash)

    sanitize_language(session_state['language'] || session_state[:language])
  end

  def self.terse_follow_up?(message)
    text = message.to_s.unicode_normalize(:nfkc).strip
    return true if Plugent::Assistant::Agent::SessionDetails.neutral_token?(text)
    return false if text.match?(/[\u0980-\u09ff]/)

    words = text.scan(/[a-zA-Z]+/)
    words.size <= 2 && !text.match?(/\A(?:hi|hey|hello|thanks|thank|yes|no)\b/i) &&
      text.match?(/\A(?:xs|s|m|l|xl|xxl|dam|daam|price|stock|black|white|blue|red|green|kalo|sada|other|same)\b/i)
  end

  def self.build_prompt_lines(clean)
    [
      ("- Last quoted cart, in displayed order: #{clean['cart'].to_json}" if clean['cart']),
      selected_item_line(clean['selected_item']),
      selected_variant_line(clean['selected_variant']),
      candidates_line(clean),
      ("- Buyer requested unresolved SKU: #{clean.dig('pending_subject', 'sku')}. Read it before a follow-up; it is not a verified product." if clean['pending_subject']),
      ("- Prior quoted lines are suspended: #{clean['suspended_cart'].to_json}. Do not restore or combine them without an explicit buyer choice." if clean['suspended_cart']),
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
    if clean['displayed_items'].present?
      return "- Products in the last displayed order: #{clean['displayed_items'].map { |item| "#{item['id']}:#{item['name']}" }.join(', ')}"
    end
    return unless clean['candidate_items'].present? && clean['selected_item'].nil?

    "- Search candidates (not a displayed list): #{clean['candidate_items'].map { |c| "#{c['id']}:#{c['name']}" }.join(', ')}"
  end

  def self.base_state(prev, language, policy_revision)
    prev.merge(
      'language' => sanitize_language(language) || prev['language'],
      'policy_revision' => policy_revision.is_a?(Integer) ? policy_revision : prev['policy_revision']
    )
  end

  def self.apply_observed_context(state, prev, message, result, observed)
    if result[:outcome] == 'clarify'
      apply_clarification(state, observed, result[:reason_code])
      return
    end

    apply_grounded_selection(state, prev, message, result[:sources], observed)
  end

  def self.apply_clarification(state, observed, reason_code)
    candidates = Array(sanitize_candidates(observed[:candidates]))
    state['candidate_items'] = candidates if candidates.any?
    state.delete('displayed_items') if candidates.any? && candidates.pluck('id') != Array(state['displayed_items']).pluck('id')
    state['pending_clarification'] = CLARIFY_REASONS[reason_code]
    state['selected_variant'] = nil if state['pending_clarification'] == 'variant'
    return unless state['pending_clarification'] == 'item' && candidates.size > 1

    state['selected_item'] = nil
    state['selected_variant'] = nil
  end

  def self.apply_grounded_selection(state, prev, message, sources, observed)
    used = Array(sources)
    return if used.empty?

    state['pending_clarification'] = nil unless state['pending_clarification'] == 'location' && observed[:location].blank?
    Plugent::Assistant::Agent::SessionDetails.update_selection(state, prev, message, used, observed)
    ids = used.select { |source| source[:kind] == 'catalogue_item' }.pluck(:id).uniq
    if ids.many?
      state['candidate_items'] = sanitize_candidates(observed.fetch(:items, {}).values_at(*ids))
      state['displayed_items'] = state['candidate_items']
    end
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

  def self.sanitize_displayed(list)
    return unless list.is_a?(Array) && list.size.between?(1, MAX_CANDIDATES)

    items = list.map { |item| sanitize_item(item) }
    items if items.all? && items.pluck('id').uniq.size == items.size
  end

  def self.suspend_subject(previous, pending, language, revision)
    return base_state(previous, language, revision).compact if previous.dig('selected_item', 'sku').to_s.downcase == pending['sku']

    clean = previous.except('selected_item', 'selected_variant', 'cart', 'quantity', 'candidate_items', 'displayed_items', 'pending_clarification')
    suspended = previous['cart'] || previous['suspended_cart']
    base_state(clean, language, revision).merge('pending_subject' => pending, 'suspended_cart' => suspended).compact
  end

  def self.sanitize_language(value)
    value if Plugent::Assistant::Interpreter::LANGUAGES.include?(value)
  end

  private_class_method :explicit_language_switch, :extract_saved_language, :terse_follow_up?,
                       :build_prompt_lines, :selected_item_line, :selected_variant_line, :candidates_line,
                       :base_state, :apply_observed_context, :apply_clarification,
                       :apply_grounded_selection, :positive_int?, :sanitize_candidates, :sanitize_displayed,
                       :suspend_subject, :sanitize_language
end
