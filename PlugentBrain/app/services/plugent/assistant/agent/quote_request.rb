# frozen_string_literal: true

# Match buyer constraints independently of the model's calculator arguments.
# Only line identities and counts may carry over from an accepted cart.
class Plugent::Assistant::Agent::QuoteRequest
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
  ADD = /\b(?:add|include)\b|যোগ\s*(?:করুন|করেন|করো)/i
  NEGATED_ADD = /\b(?:not|never|don['’]?t|na)\b|না(?:\s|[।.!?]|$)/i

  def initialize(question, state)
    @text = question.downcase.unicode_normalize(:nfkc)
    @state = state.to_h.deep_stringify_keys
    @skus = Matcher.extract_skus(@text)
    pending = Plugent::Assistant::Agent::PendingSubject.for_follow_up(question, state)
    @skus = [pending] if @skus.empty? && pending
    @areas = @text.scan(AREA).uniq
    @previous = Array(@state['cart'])
    @displayed_choice = Plugent::Assistant::Agent::DisplayedChoice.new(question, state)
  end

  def matches?(meta)
    lines = meta[:cart]
    return @skus.empty? if lines.blank?
    return false if @displayed_choice.requested? && !lines.any? { |line| @displayed_choice.allows?(line[:item_id]) }

    skus = lines.map { |line| meta[:items].dig(line[:item_id], :sku).to_s.downcase }
    return false unless (@skus - skus).empty?
    return false unless resolved_subjects?(meta, lines)
    return false unless location_matches?(meta[:location])

    labels = skus + meta[:items].values.filter_map { |item| item[:name]&.downcase }
    counts = quantities(@text, labels)
    return false if counts.empty? && @previous.empty? && !accepted_quantity?(lines)
    if @previous.any? && counts.one? && @skus.one? && ADD.match?(@text) && !NEGATED_ADD.match?(@text)
      return extended_cart?(meta, skus, counts.first)
    end
    if @previous.many? && counts.one? && EDIT.match?(@text)
      return edited_cart?(lines, skus, counts.first)
    end
    return false if @skus.any? && (skus - @skus).any? && !@text.match?(/[,;+&]|\b(?:and|plus|add|ar)\b|এবং|আর/)

    segments = @text.split(/\s*(?:[,;+&]|\b(?:and|plus|ar)\b|এবং|আর)\s*/)
    return false unless segments.all? { |segment| segment_matches?(segment, lines, skus, meta, labels) }

    return false if counts.any? && counts.sum != lines.sum { |line| line[:quantity] }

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

  def accepted_quantity?(lines)
    lines.one? && @state.dig('selected_item', 'id') == lines.first[:item_id] &&
      @state['quantity'].is_a?(Integer) && @state['quantity'] == lines.first[:quantity]
  end

  def resolved_subjects?(meta, lines)
    return true if @skus.any? || @previous.any?
    return lines.all? { |line| @displayed_choice.allows?(line[:item_id]) } if @displayed_choice.requested?

    named = meta[:items].filter_map { |id, item| id if item.values_at(:name, :sku).any? { |name| mentions_name?(@text, name) } }
    return lines.all? { |line| named.include?(line[:item_id]) } if named.any?

    selected = @state.dig('selected_item', 'id')
    selected.present? && referential_quote? && lines.all? { |line| line[:item_id] == selected }
  end

  def referential_quote?
    return true if @text.match?(/\b(?:it|them|those|these|same|this|that|again|eta|oita)\b|ওইটার|ওটার|এটার|সেটার|এটা|ওটা/)

    rest = @text.gsub(AREA, ' ').gsub(COUNT, ' ').gsub(Matcher::SIZE_PATTERN, ' ').gsub(Matcher::COLOUR_WORDS, ' ')
    return false if rest.match?(/\p{N}/)

    words = rest.scan(/[\p{L}\p{M}]+/)
    (words - %w[total quote subtotal altogether delivery deliver ship to for in e please keep make now of
                how much what is are the can i get want need buy actually na piece pieces unit units ta ti না টা টি মোট কত দাম ডেলিভারি দিন করে দিন]).empty?
  end

  def mentions_name?(text, name)
    return false unless name.is_a?(String) && name.present?

    pattern = /(?<![\p{L}\p{M}\p{N}_-])#{Regexp.escape(name.unicode_normalize(:nfkc).downcase)}(?:(?![\p{L}\p{M}\p{N}_-])|(?=-(?:এর|er)(?![\p{L}\p{M}\p{N}])))/
    last = nil
    text.scan(pattern) { last = Regexp.last_match }
    last.present? && !last.pre_match.match?(/(?:\b(?:not|except|no|don['’]?t\s+want)|বাদে)\s*\z/) &&
      !last.post_match.match?(/\A\s*(?:না|বাদে)(?![\p{L}\p{M}])/)
  end

  def extended_cart?(meta, skus, quantity)
    lines = meta.fetch(:cart)
    saved = @previous.to_h { |line| [line.values_at('item_id', 'variant_id'), line['quantity']] }
    targets = lines.each_index.select { |index| skus[index] == @skus.first && requested_options_match?(lines[index], meta, saved) }
    return false unless targets.one? && saved.size == @previous.size

    identity = lines[targets.first].values_at(:item_id, :variant_id)
    identities = lines.map { |line| line.values_at(:item_id, :variant_id) }
    expected = saved.keys | [identity]
    return false unless identities.size == expected.size && identities.uniq.size == expected.size && (identities - expected).empty?

    lines.all? do |line|
      key = line.values_at(:item_id, :variant_id)
      line[:quantity] == saved.fetch(key, 0) + (key == identity ? quantity : 0)
    end
  end

  def requested_options_match?(line, meta, saved)
    item = meta[:items][line[:item_id]]
    return false unless item

    matcher = Matcher.new(@text)
    variant = meta[:variants][line[:variant_id]]
    return matcher.allow_item_values?(item, []) unless line[:variant_id]
    return false unless variant && new_variant_bound?(line, variant, saved)

    item[:product_colour_only] ? matcher.match_variant?(variant, item, [variant]) : matcher.matches_saved_options?(variant[:options])
  end

  def new_variant_bound?(line, variant, saved)
    return true if saved.key?(line.values_at(:item_id, :variant_id))

    selected = @state['selected_variant']
    return true if selected && selected['id'] == line[:variant_id] && selected['item_id'] == line[:item_id] && selected['options'] == variant[:options]

    options = variant[:options].to_h.stringify_keys
    return false if (options.keys - %w[size color colour]).any?

    (options['size'].blank? || @text.match?(Matcher::SIZE_PATTERN)) &&
      (!options.keys.intersect?(%w[color colour]) || @text.match?(Matcher::COLOUR_WORDS))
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
    return destination.blank? if @areas.many?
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
    named = meta[:items].filter_map { |id, item| id if mentions_name?(segment, item[:name]) }
    matching = matching.select { |line| named.include?(line[:item_id]) } if requested.empty? && named.any?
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
