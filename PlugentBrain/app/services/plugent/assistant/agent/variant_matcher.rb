# frozen_string_literal: true

class Plugent::Assistant::Agent::VariantMatcher
  EXTRA_COLOURS = {
    black: %w[blak blck],
    white: %w[wht whit],
    navy: ['navy blue', 'navy', 'নেভি ব্লু', 'নেভি'],
    maroon: %w[maroon মেরুন],
    pink: %w[pink গোলাপি গোলাপী golapi],
    grey: %w[grey gray ধূসর dhusor],
    yellow: %w[yellow হলুদ holud],
    purple: %w[purple violet বেগুনি বেগুনী beguni],
    beige: %w[beige cream বেইজ],
    brown: %w[brown খয়েরি খয়েরি বাদামি বাদামী badami],
    olive: %w[olive অলিভ],
    gold: %w[gold golden সোনালি সোনালী sonali],
    silver: %w[silver রুপালি রুপালী rupali],
    off_white: ['off white', 'অফ হোয়াইট', 'অফ হোয়াইট']
  }.freeze
  ALL_COLOURS = Plugent::Assistant::PhotoColourHint::NAMES.merge(EXTRA_COLOURS) { |_k, base, extra| (base + extra).uniq }.freeze
  COLOUR_LOOKUP = ALL_COLOURS.each_with_object({}) do |(colour, names), lookup|
    names.each { |name| lookup[name] = colour }
  end.freeze
  COLOUR_WORDS = /(?<![\p{L}\p{M}\p{N}])#{Regexp.union(COLOUR_LOOKUP.keys.sort_by { |name| -name.length })}(?![\p{L}\p{M}\p{N}])/
  SKU_EXTRACT = /(?<![A-Za-z0-9-])(?:(?=[a-z0-9-]*\d)[a-z][a-z0-9]*(?:-[a-z0-9]+)+|(?:hidden|secret)-[a-z0-9]+)(?![A-Za-z0-9-])/i
  SIZE_PATTERN = /(?<![\p{Alnum}'’])(xs|s|m|l|xl|xxl)\b/
  SIZE_CORRECTION = /\A(?:no|na|actually|instead|না)\s+(xs|s|m|l|xl|xxl)\s*[.!?]?\z/i
  NEGATION_BEFORE = /(?:\b(?:not|except|no)|বাদে)\s*\z/
  NEGATION_AFTER = /\A\s+(?:ta\s+na\b|না(?![\p{L}\p{M}])|বাদ(?![\p{L}\p{M}]))/

  def self.extract_skus(question)
    cleaned = question.to_s.unicode_normalize(:nfkc).downcase.gsub(/([a-z0-9])-(?=[\u0980-\u09ff])/i, '\1 ')
    cleaned.scan(SKU_EXTRACT).uniq
  end

  def initialize(question, session_state: nil)
    normalized = question.unicode_normalize(:nfkc).downcase.gsub(/([a-z0-9])-(?=[\u0980-\u09ff])/i, '\1 ')
    correction = normalized.lines.reverse_each.lazy.filter_map { |line| SIZE_CORRECTION.match(line.strip) }.first
    @requested_sizes = correction ? [correction[1]] : normalized.gsub(SKU_EXTRACT, '').scan(SIZE_PATTERN).flatten.uniq
    @requested_colours = extract_colours(normalized)
    @saved_variant = extract_saved_variant(session_state)
  end

  def allow_item_values?(item, variants)
    sizes, colours = effective_constraints(item)
    return false if sizes.any?
    return true if colours.empty?
    return false if any_variant_colour?(variants)

    product_colour_matches?(item, colours)
  end

  def match_variant?(variant, item, variants)
    options = normalize_options(variant[:options])
    sizes, colours = effective_constraints(item)
    return false unless size_matches?(options, sizes)
    return true if colours.empty?

    colour = variant_colour(options)
    return colours.include?(colour) if colour && colour != :conflicting
    return false if colour == :conflicting || any_variant_colour?(variants)

    product_colour_matches?(item, colours)
  end

  def matches_saved_options?(raw_options)
    options = normalize_options(raw_options)
    return false if @requested_sizes.any? && !size_matches?(options, @requested_sizes)
    return true if @requested_colours.empty?

    colour = variant_colour(options)
    colour.present? && colour != :conflicting && @requested_colours.include?(colour)
  end

  def display_options(raw_options)
    options = normalize_options(raw_options)
    colour = raw_colour_values(options).first
    result = options.except('colour')
    result['color'] = colour if colour.present?
    result
  end

  private

  def extract_saved_variant(session_state)
    return unless session_state.is_a?(Hash)

    variant = session_state['selected_variant'] || session_state[:selected_variant]
    return unless variant.is_a?(Hash)

    raw = variant.stringify_keys
    options = normalize_options(raw['options'])
    return unless raw['item_id'].is_a?(Integer) && options.any?

    { item_id: raw['item_id'], size: options['size'].to_s.downcase.presence, colour: variant_colour(options) }
  end

  def effective_constraints(item)
    return [@requested_sizes, @requested_colours] unless saved_applies?(item)

    sizes = inherit_saved_sizes? ? Array(@saved_variant[:size]) : @requested_sizes
    colours = @requested_colours.presence || saved_colours
    [sizes, colours]
  end

  def inherit_saved_sizes?
    @requested_sizes.empty? && !colour_switched?
  end

  def colour_switched?
    @requested_colours.any? && @saved_variant[:colour] && @requested_colours.exclude?(@saved_variant[:colour])
  end

  def saved_colours
    colour = @saved_variant[:colour]
    colour && colour != :conflicting ? [colour] : []
  end

  def saved_applies?(item)
    @saved_variant.present? && item[:id] == @saved_variant[:item_id]
  end

  def size_matches?(options, sizes)
    return true if sizes.empty?

    size = options['size'].to_s.downcase
    size.present? && sizes.include?(size)
  end

  def any_variant_colour?(variants)
    variants.any? { |variant| raw_colour_values(normalize_options(variant[:options])).any? }
  end

  def product_colour_matches?(item, colours)
    recorded = item_colours(item)
    recorded.any? && recorded.all? { |colour| colours.include?(colour) }
  end

  def item_colours(item)
    fields = normalize_options(item[:custom_fields])
    explicit = variant_colour(fields)
    return explicit == :conflicting ? [] : [explicit] if explicit

    item[:name].to_s.split('/').flat_map { |part| extract_colours(part) }.uniq
  end

  def variant_colour(options)
    raw_values = raw_colour_values(options)
    return nil if raw_values.empty?

    resolved = raw_values.map { |value| resolve_colour(value) }.uniq
    resolved.one? ? resolved.first : :conflicting
  end

  def raw_colour_values(options)
    [options['color'], options['colour']].select(&:present?)
  end

  def resolve_colour(value)
    primary = normalize_text(value).split(%r{\s+with\b|[,/]}, 2).first.to_s
    matched = extract_colours(primary)
    return matched.first if matched.one?

    primary.presence
  end

  def extract_colours(text)
    matched = []
    normalize_text(text).scan(COLOUR_WORDS) do
      region = Regexp.last_match
      next if NEGATION_BEFORE.match?(region.pre_match) || NEGATION_AFTER.match?(region.post_match)

      matched << COLOUR_LOOKUP.fetch(region[0])
    end
    matched.uniq
  end

  def normalize_options(raw)
    return {} unless raw.is_a?(Hash)

    raw.each_with_object({}) do |(key, value), acc|
      next unless value.is_a?(String)

      cleaned = value.unicode_normalize(:nfkc).strip
      acc[key.to_s.strip.downcase] = cleaned if cleaned.present?
    end
  end

  def normalize_text(text)
    text.to_s.unicode_normalize(:nfkc).downcase.tr('-', ' ').squish
  end
end
