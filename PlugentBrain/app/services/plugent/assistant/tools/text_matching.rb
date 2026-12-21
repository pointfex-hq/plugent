# frozen_string_literal: true

module Plugent::Assistant::Tools::TextMatching
  BANGLA_DIGITS = '০১২৩৪৫৬৭৮৯'
  ASCII_DIGITS = '0123456789'
  BANGLA_SUFFIX = /(?:-এর|ের|টার|টির|টা|টি|গুলোর|গুলো|তে)\z/
  # Spelling match floor for pg_trgm strict word similarity, tuned on the T0.2 evaluation set.
  SIMILARITY_THRESHOLD = 0.4
  SIMILARITY_MIN_LENGTH = 3
  # Each term costs about one keyword scan of the shop's rows, so the spelling pass reads at most four.
  SIMILARITY_MAX_TERMS = 4
  STOPWORDS = %w[
    a an the is are was were be to of in on at for from with by about do does did
    can could would should will you your we our me my it this that these those
    what which where when how who why please tell show give find get have has
    ki er ta ti ar arki bolben bolun dekhan dekhao dekhte chai ache ase hobe
    কি এর টা টি আর বলবেন বলুন দেখান দেখতে চাই আছে হবে
  ].freeze

  module_function

  def normalize(text)
    text.to_s.unicode_normalize(:nfkc).tr(BANGLA_DIGITS, ASCII_DIGITS).downcase.squish
  end

  def tokens(text)
    raw = normalize(text).scan(/[\p{L}\p{M}\p{N}]+/)
    cleaned = raw.map { |word| word.sub(BANGLA_SUFFIX, '') }.select { |word| word.length >= 2 }
    filtered = cleaned - STOPWORDS
    filtered.any? ? filtered.uniq : cleaned.uniq
  end

  def stock_state(stock)
    return 'unknown' if stock.nil?

    stock.positive? ? 'in_stock' : 'out_of_stock'
  end

  def format_money(amount)
    Plugent::Money.format(amount) unless amount.nil?
  end

  def flatten_values(value)
    case value
    when Hash then value.flat_map { |key, nested| [key.to_s, *flatten_values(nested)] }
    when Array then value.flat_map { |nested| flatten_values(nested) }
    when nil then []
    else [value.to_s]
    end
  end
end
