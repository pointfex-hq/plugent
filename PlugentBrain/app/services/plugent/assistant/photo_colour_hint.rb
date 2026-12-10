# frozen_string_literal: true

module Plugent::Assistant
  module PhotoColourHint
    NAMES = {
      blue: ['royal blue', 'blue', 'নীল', 'nil', 'neel'],
      black: %w[black কালো kalo],
      white: %w[white সাদা sada],
      tan: ['tan', 'ট্যান'],
      red_brown: ['reddish brown', 'red brown', 'oxblood', 'burgundy', 'লালচে বাদামি', 'লালচে বাদামী', 'অক্সব্লাড'],
      green: %w[green সবুজ shobuj sobuj],
      red: %w[red লাল lal],
      orange: %w[orange কমলা komola]
    }.freeze
    COLOURS = NAMES.each_with_object({}) do |(colour, names), lookup|
      names.each { |name| lookup[name] = colour }
    end.freeze
    WORDS = /(?<![\p{L}\p{M}\p{N}])#{Regexp.union(COLOURS.keys.sort_by { |name| -name.length })}(?![\p{L}\p{M}\p{N}])/

    def self.from_caption(text)
      matched = []
      normalize(text).scan(WORDS) do
        region = Regexp.last_match
        next if region.pre_match.match?(/(?:\b(?:not|except|no)|বাদে)\s*\z/) ||
                region.post_match.match?(/\A\s+(?:ta\s+na\b|না(?![\p{L}\p{M}])|বাদ(?![\p{L}\p{M}]))/)

        matched << COLOURS.fetch(region[0])
      end
      matched.uniq!
      matched.one? ? matched.first : nil
    end

    def self.from_catalogue(value)
      primary = normalize(value).split(/\s+with\b|[,\/]/, 2).first.to_s
      from_caption(primary)
    end

    def self.normalize(text)
      text.to_s.unicode_normalize(:nfkc).downcase.tr('-', ' ').squish
    end
    private_class_method :normalize
  end
end
