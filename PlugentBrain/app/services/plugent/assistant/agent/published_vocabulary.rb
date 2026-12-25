# frozen_string_literal: true

# Only canonicalize for comparison. Render original published values.
module Plugent::Assistant::Agent::PublishedVocabulary
  module_function

  def normalize(value)
    value.to_s.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0123456789').squish
  end

  def boundary(value)
    /(?<![\p{L}\p{M}\p{N}])#{Regexp.escape(value)}(?![\p{L}\p{M}\p{N}])/
  end

  # Prefer the full label over an embedded shorter one. Equal labels
  # belonging to different fields are ambiguous, even across scripts.
  def matches(text, pairs)
    grouped = pairs.group_by { |_, value| normalize(value) }
    grouped.delete('')
    remaining = normalize(text)
    grouped.keys.sort_by { |value| -value.size }.each_with_object({}) do |value, result|
      pattern = boundary(value)
      next unless remaining.match?(pattern)

      remaining = remaining.gsub(pattern, ' ')
      keys = grouped.fetch(value).map(&:first).uniq
      next unless keys.one?

      (result[keys.first] ||= []) << value
    end
  end

  def requested_fields(question, labels)
    pairs = labels.to_h.filter_map do |key, value|
      title = value.to_s.split(' · ').first.to_s
      [key, title] if title.size.between?(2, 80)
    end
    matches(question, pairs).keys
  end

  def options(question, variants)
    pairs = variants.flat_map do |variant|
      variant.fetch(:options, {}).to_h.filter_map do |key, value|
        next if %w[size colour color].include?(key.to_s) || !value.is_a?(String)
        next if normalize(value).match?(/\A\d+\z/)

        [key.to_s, value]
      end
    end
    matches(question, pairs)
  end

  def satisfies?(raw, constraints)
    options = raw.to_h.stringify_keys
    constraints.all? { |field, values| values.include?(normalize(options[field])) }
  end
end
