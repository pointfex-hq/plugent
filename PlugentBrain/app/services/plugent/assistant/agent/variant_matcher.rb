# frozen_string_literal: true

class Plugent::Assistant::Agent::VariantMatcher
  EXTRA_COLOURS = {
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
  ALL_COLOURS = Plugent::Assistant::PhotoColourHint::NAMES.merge(EXTRA_COLOURS).freeze
  COLOUR_LOOKUP = ALL_COLOURS.each_with_object({}) do |(colour, names), lookup|
    names.each { |name| lookup[name] = colour }
  end.freeze
  COLOUR_WORDS = /(?<![\p{L}\p{M}\p{N}])#{Regexp.union(COLOUR_LOOKUP.keys.sort_by { |name| -name.length })}(?![\p{L}\p{M}\p{N}])/
  SIZE_PATTERN = /(?<![\p{Alnum}'’])(xs|s|m|l|xl|xxl)\b/
  NEGATION_BEFORE = /(?:\b(?:not|except|no)|বাদে)\s*\z/
  NEGATION_AFTER = /\A\s+(?:ta\s+na\b|না(?![\p{L}\p{M}])|বাদ(?![\p{L}\p{M}]))/

  def initialize(question)
    normalized = question.unicode_normalize(:nfkc).downcase
    @requested_sizes = normalized.gsub(Plugent::Assistant::Router::SKU, '').scan(SIZE_PATTERN).flatten.uniq
    @requested_colours = extract_colours(normalized)
  end

  def allow_item_values?(item, variants)
    return false if @requested_sizes.any?
    return true if @requested_colours.empty?
    return false if any_variant_colour?(variants)

    product_colour_matches?(item)
  end

  def match_variant?(variant, item, variants)
    options = normalize_options(variant[:options])
    return false unless size_matches?(options)
    return true if @requested_colours.empty?

    colour = variant_colour(options)
    return @requested_colours.include?(colour) if colour && colour != :conflicting
    return false if colour == :conflicting || any_variant_colour?(variants)

    product_colour_matches?(item)
  end

  def display_options(raw_options)
    options = normalize_options(raw_options)
    colour = raw_colour_values(options).first
    result = options.except('colour')
    result['color'] = colour if colour.present?
    result
  end

  private

  def size_matches?(options)
    return true if @requested_sizes.empty?

    size = options['size'].to_s.downcase
    size.present? && @requested_sizes.include?(size)
  end

  def any_variant_colour?(variants)
    variants.any? { |variant| raw_colour_values(normalize_options(variant[:options])).any? }
  end

  def product_colour_matches?(item)
    colours = item_colours(item)
    colours.any? && colours.all? { |colour| @requested_colours.include?(colour) }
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
