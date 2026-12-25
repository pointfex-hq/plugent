# frozen_string_literal: true

# Match buyer constraints independently of the model's calculator arguments.
# Only line identities and counts may carry over from an accepted cart.
class Plugent::Assistant::Agent::QuoteRequest
  Vocabulary = Plugent::Assistant::Agent::PublishedVocabulary
  Matcher = Plugent::Assistant::Agent::VariantMatcher
  Fees = Plugent::Assistant::Tools::GetDeliveryFee
  WORDS = {
    'one' => 1, 'two' => 2, 'three' => 3, 'four' => 4, 'five' => 5,
    'এক' => 1, 'দুই' => 2, 'তিন' => 3, 'চার' => 4, 'পাঁচ' => 5,
    'ek' => 1, 'dui' => 2, 'tin' => 3, 'char' => 4, 'pach' => 5
  }.freeze
  COUNT = /(?<![\p{L}\p{M}\d.,৳-])(\d{1,2}|#{Regexp.union(WORDS.keys)})(?:\s*(?:টা|টি|ta|ti|pcs?|pieces?|units?))?(?![\p{L}\p{M}\d-]|\.\d|\s*(?:৳|bdt|taka|টাকা|%|kg|ml|cm|inch|gb|days?))/
  AREAS = (Fees::INSIDE_AREAS + Fees::OUTSIDE_AREAS + Fees::REVIEW_AREAS + ['inside dhaka', 'outside dhaka']).freeze
  AREA = /(?<![\p{L}\p{M}])(?:#{Regexp.union(AREAS.sort_by { |area| -area.length })})(?![\p{L}\p{M}])/
  TOTAL = /\b(?:total|quote|subtotal|altogether|mot)\b|মোট|সর্বমোট/
  EDIT = /\b(?:change|update|make|instead|korun|koro)\b|করুন|বদলে|করে দিন/

  def initialize(question, state)
    @text = question.downcase.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0123456789')
    @state = state.to_h.deep_stringify_keys
    @skus = Matcher.extract_skus(@text)
    @areas = @text.scan(AREA).uniq
    @previous = Array(@state['cart'])
  end

  def matches?(meta)
    lines = meta[:cart]
    return @skus.empty? if lines.blank?

    skus = lines.map { |line| meta[:items].dig(line[:item_id], :sku).to_s.downcase }
    return false unless (@skus - skus).empty?
    return false unless location_matches?(meta[:location])
    return false unless lines.all? { |line| variant_bound?(line, meta) }

    labels = skus + meta[:items].values.filter_map { |item| item[:name]&.downcase }
    # A numeric specification cannot double as a requested quantity.
    labels += meta[:variants].values.flat_map { |variant| variant.fetch(:options, {}).values }.map { |v| Vocabulary.normalize(v) }
    counts = quantities(@text, labels)
    return false if counts.empty? && !saved_quantities?(lines)

    if @previous.many? && counts.one? && EDIT.match?(@text)
      return edited_cart?(lines, skus, counts.first)
    end
    return false if @skus.any? && (skus - @skus).any? && !@text.match?(/[,;+&]|\b(?:and|plus|add|ar)\b|এবং|আর/)

    segments = @text.split(/\s*(?:[,;+&]|\b(?:and|plus|ar)\b|এবং|আর)\s*/)
    return false unless segments.all? { |segment| segment_matches?(segment, lines, skus, meta, labels) }

    # A matching sum alone can hide an invented split between items.
    return false if counts.any? && counts.sort != lines.pluck(:quantity).sort

    consistent_follow_up?(lines, counts)
  end

  # Recover without another model send only for an explicit, fully bound request.
  def explicit?(meta)
    return false unless meta[:cart].present? && @areas.one? && TOTAL.match?(@text)
    return false if meta[:variants].any? || @text.match?(/[;]|\bor\b|অথবা/)

    segments = @text.split(/\s*(?:[,;+&]|\b(?:and|plus|ar)\b|এবং|আর)\s*/)
    return false unless segments.size == meta[:cart].size

    meta[:cart].all? do |line|
      sku = meta[:items].dig(line[:item_id], :sku).to_s.downcase
      next false if sku.blank?

      parts = segments.select { |part| mentions_sku?(part, sku) }
      parts.one? && quantities(parts.first, [sku]) == [line[:quantity]]
    end
  end

  private

  def variant_bound?(line, meta)
    return true unless line[:variant_id]

    id = line[:item_id]
    options = meta[:variants].dig(line[:variant_id], :options)
    return false if options.blank?
    previous_line = @previous.any? { |old| old.values_at('item_id', 'variant_id') == [id, line[:variant_id]] }
    saved = @state['selected_variant']
    inherited = saved && saved['item_id'] == id ? saved['options'].to_h : {}

    sku = meta[:items].dig(id, :sku).to_s.downcase
    segments = meta[:cart].one? ? [@text] : @text.split(/\s*(?:[,;+&]|\b(?:and|plus|ar)\b|এবং|আর)\s*/)
    segments.any? do |segment|
      next false unless meta[:cart].one? || (sku.present? && mentions_sku?(segment, sku))

      words = Vocabulary.normalize(segment.gsub(Matcher::SKU_EXTRACT, ' '))
      next false if meta[:cart].one? && !compatible_options?(words, options, meta[:items][id])

      options.all? do |field, option|
        value = Vocabulary.normalize(option)
        prior = inherited[field] || (inherited['color'] if field == 'colour')
        value.present? && (words.match?(Vocabulary.boundary(value)) || previous_line || Vocabulary.normalize(prior) == value)
      end
    end
  end

  def compatible_options?(words, options, item)
    matcher = Matcher.new(words)
    if item&.dig(:product_colour_only)
      matcher.match_variant?({ options: options }, item, [{ options: options }])
    else
      matcher.matches_saved_options?(options)
    end
  end

  def saved_quantities?(lines)
    if @previous.empty?
      line = lines.first
      return lines.one? && @state.dig('selected_item', 'id') == line[:item_id] &&
             @state.dig('selected_variant', 'id') == line[:variant_id] && @state['quantity'] == line[:quantity]
    end

    lines.size == @previous.size && lines.all? do |line|
      @previous.any? { |old| old.values_at('item_id', 'variant_id', 'quantity') == line.values_at(:item_id, :variant_id, :quantity) }
    end
  end

  def edited_cart?(lines, skus, quantity)
    targets = lines.each_index.select { |i| skus[i].present? && mentions_sku?(@text, skus[i]) }
    return false unless targets.one? && lines.size == @previous.size

    saved = @previous.to_h { |line| [line.values_at('item_id', 'variant_id'), line['quantity']] }
    lines.each_with_index.all? do |line, i|
      old = saved[line.values_at(:item_id, :variant_id)]
      old && line[:quantity] == (i == targets.first ? quantity : old)
    end
  end

  def mentions_sku?(text, sku)
    text.match?(/(?<![\p{L}\d])#{Regexp.escape(sku)}(?![\p{L}\d])/)
  end

  def location_matches?(location)
    destination = location.to_s.downcase.squish
    return @areas.one? && @areas.first == destination if @areas.any?
    return true if destination.present? && @text.include?(destination)

    destination == @state['delivery_location'].to_s.downcase.squish
  end

  def quantities(text, skus)
    stripped = skus.compact_blank.sort_by { |sku| -sku.size }.reduce(text) do |value, sku|
      value.gsub(/(?<![\p{L}\d])#{Regexp.escape(sku)}(?![\p{L}\d])/, ' ')
    end
    stripped.tr('০১২৩৪৫৬৭৮৯', '0123456789').scan(COUNT).flatten.map { |word| WORDS.fetch(word) { word.to_i } }
  end

  def segment_matches?(segment, lines, skus, meta, labels)
    requested = Matcher.extract_skus(segment)
    requested |= skus.compact_blank.select { |sku| mentions_sku?(segment, sku) }
    matching = lines.select.with_index { |_, index| requested.empty? || requested.include?(skus[index]) }
    if meta[:variants].any? && segment.match?(Matcher::SIZE_PATTERN)
      matcher = Matcher.new(segment)
      matching = matching.select do |line|
        options = meta[:variants].dig(line[:variant_id], :options)
        next false unless options

        item = meta[:items][line[:item_id]]
        if item[:product_colour_only]
          matcher.match_variant?({ options: options }, item, [{ options: options }])
        else
          matcher.matches_saved_options?(options)
        end
      end
    end
    return false if matching.empty?
    return true if matching.size == lines.size

    counts = quantities(segment, labels)
    counts.empty? || counts.sum == matching.sum { |line| line[:quantity] }
  end

  def consistent_follow_up?(lines, counts)
    return true if @previous.empty? || @skus.any?
    return true unless @areas.any? || @text.match?(TOTAL) || counts.any?

    old_items = @previous.pluck('item_id').uniq.sort
    return false unless lines.pluck(:item_id).uniq.sort == old_items
    return true if @text.match?(Matcher::SIZE_PATTERN) || @text.match?(Matcher::COLOUR_WORDS)

    previous = @previous.to_h { |line| [line.values_at('item_id', 'variant_id'), line['quantity']] }
    lines.size == previous.size && lines.all? do |line|
      amount = previous[line.values_at(:item_id, :variant_id)]
      amount && (counts.any? || line[:quantity] == amount)
    end
  end
end
