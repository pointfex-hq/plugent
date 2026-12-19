# frozen_string_literal: true

module Plugent::Assistant::ClaimNumbers
  WORDS = %w[zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen].freeze
  TENS = %w[twenty thirty forty fifty sixty seventy eighty ninety].zip((2..9).map { |digit| digit * 10 }).to_h.freeze
  LOCAL = %w[শূন্য এক দুই তিন চার পাঁচ ছয় সাত আট নয় দশ].each_with_index.to_h.merge(
    %w[shunno ek dui tin char pach choy shat aat noy dosh].each_with_index.to_h
  ).freeze
  SCALE = { 'hundred' => 100, 'sho' => 100, 'শ' => 100, 'thousand' => 1000, 'hajar' => 1000, 'হাজার' => 1000 }.freeze
  TOKEN = /[0-9]+(?:\.[0-9]+)?\s?k\b|[0-9]+(?:\.[0-9]+)?|[\p{L}\p{M}]+/i

  def self.call(text)
    normalized = text.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0-9')
                     .gsub(Plugent::Assistant::Router::SKU, '').gsub(/(?<=\d),(?=\d)/, '')
    values = []
    words = []
    normalized.scan(TOKEN).excluding('and').each do |token|
      if word_value(token)
        words << token
      else
        values << fold(words) unless words.empty?
        words.clear
        values << numeric(token) if token.match?(/\A\d/)
      end
    end
    values << fold(words) unless words.empty?
    values.sort
  end

  def self.numeric(token)
    BigDecimal(token.delete_suffix('k').strip) * (token.end_with?('k') ? 1_000 : 1)
  end

  def self.word_value(word)
    WORDS.index(word) || TENS[word] || LOCAL[word] || SCALE[word] || hundreds(word)
  end

  def self.hundreds(word)
    prefix = word[/\A(.+?)(?:শ|শত|sho)\z/, 1]
    LOCAL[prefix] * 100 if LOCAL.key?(prefix)
  end

  def self.fold(words)
    total = 0
    subtotal = 0
    words.each do |word|
      value = word_value(word)
      case value
      when 1000
        total += [subtotal, 1].max * 1000
        subtotal = 0
      when 100
        subtotal = [subtotal, 1].max * 100
      else
        subtotal += value
      end
    end
    BigDecimal((total + subtotal).to_s)
  end

  private_class_method :numeric, :word_value, :hundreds, :fold
end
