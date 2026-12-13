# frozen_string_literal: true

class Plugent::Assistant::Tools::VariantQueryFilter
  Matching = Plugent::Assistant::Tools::TextMatching
  Matcher = Plugent::Assistant::Agent::VariantMatcher
  OPTION_LABELS = %w[size sizes color colour colors colours option options variant variants সাইজ রঙ কালার].freeze

  def initialize(query)
    @raw_query = query.to_s.strip
    @matcher = Matcher.new(@raw_query)
    @normalized = normalize_text(@raw_query)
    @sizes = @normalized.scan(Matcher::SIZE_PATTERN).flatten.uniq
    @colours = extract_colours(@normalized)
    @extra_tokens = extract_extra_tokens(@normalized)
  end

  def empty_constraints?
    @sizes.empty? && @colours.empty? && @extra_tokens.empty?
  end

  def filter(serialized_variants)
    return [] if empty_constraints?

    serialized_variants.select { |variant| match_variant?(variant) }
  end

  private

  def match_variant?(variant)
    options = normalize_options(variant[:options])
    return false unless size_matches?(options)
    return false unless colour_matches?(options)

    extra_tokens_match?(options)
  end

  def size_matches?(options)
    return true if @sizes.empty?

    size = options['size'].to_s.downcase
    size.present? && @sizes.include?(size)
  end

  def colour_matches?(options)
    return true if @colours.empty?

    colour = variant_colour(options)
    colour.present? && colour != :conflicting && @colours.include?(colour)
  end

  def extra_tokens_match?(options)
    return true if @extra_tokens.empty?

    values = options.values.map { |value| Matching.normalize(value) }
    value_tokens = values.flat_map { |value| tokenize(value) }.uniq
    @extra_tokens.all? { |token| values.include?(token) || value_tokens.include?(token) }
  end

  def variant_colour(options)
    raw = [options['color'], options['colour']].select(&:present?)
    return nil if raw.empty?

    resolved = raw.map { |value| resolve_colour(value) }.uniq
    resolved.one? ? resolved.first : :conflicting
  end

  def resolve_colour(value)
    primary = normalize_text(value).split(%r{\s+with\b|[,/]}, 2).first.to_s
    matched = extract_colours(primary)
    return matched.first if matched.one?

    primary.presence
  end

  def extract_colours(text)
    matched = []
    text.scan(Matcher::COLOUR_WORDS) do
      region = Regexp.last_match
      next if Matcher::NEGATION_BEFORE.match?(region.pre_match) || Matcher::NEGATION_AFTER.match?(region.post_match)

      matched << Matcher::COLOUR_LOOKUP.fetch(region[0])
    end
    matched.uniq
  end

  def extract_extra_tokens(text)
    stripped = text.gsub(Matcher::COLOUR_WORDS, ' ').gsub(Matcher::SIZE_PATTERN, ' ')
    tokenize(stripped) - OPTION_LABELS
  end

  def tokenize(text)
    Matching.normalize(text).scan(/[\p{L}\p{M}\p{N}]+/).uniq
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
    text.to_s.unicode_normalize(:nfkc).tr(Matching::BANGLA_DIGITS, Matching::ASCII_DIGITS).downcase.tr('-/', '  ').squish
  end
end
