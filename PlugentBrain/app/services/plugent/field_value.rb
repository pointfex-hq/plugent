# frozen_string_literal: true

require 'bigdecimal'

module Plugent::FieldValue
  TYPES = %w[text choice boolean integer decimal].freeze
  STATES = %w[varies unknown not_applicable].freeze

  def self.patch(type, input, key, previous: nil, choices: [])
    return [:absent] unless input.key?(key)
    return [:clear] if input[key].nil?

    value = decode(type, input[key], choices: choices)
    previous.eql?(value) ? [:unchanged] : [:set, value]
  end

  def self.decode(type, value, choices: [])
    raise ArgumentError unless TYPES.include?(type)
    return decode_state(value) if value.is_a?(Hash)
    return value if value == ''
    return value if type == 'boolean' && [true, false].include?(value)

    text = normalize(type, value)
    parse(type, text, choices)
  end

  def self.decode_state(value)
    raise ArgumentError unless value.keys == ['state'] && STATES.include?(value['state'])

    { 'state' => value['state'] }
  end

  def self.normalize(type, value)
    value = value.to_s if value.is_a?(Integer) && %w[integer decimal].include?(type)
    raise ArgumentError unless value.is_a?(String) && value.valid_encoding? && value.length <= 500
    raise ArgumentError if value.include?("\0")

    value
  end

  def self.parse(type, text, choices)
    case type
    when 'text' then text
    when 'choice' then choice(text, choices)
    when 'integer' then integer(text)
    when 'boolean' then { 'true' => true, 'false' => false }.fetch(text) { raise ArgumentError }
    when 'decimal' then decimal(text)
    end
  end

  def self.choice(text, choices)
    raise ArgumentError unless choices.include?(text)

    text
  end

  def self.integer(text)
    raise ArgumentError unless /\A-?[0-9]{1,18}\z/.match?(text)

    Integer(text, 10)
  end

  def self.decimal(text)
    raise ArgumentError unless /\A-?[0-9]{1,30}(?:\.[0-9]{1,30})?\z/.match?(text)

    number = BigDecimal(text)
    number.zero? ? '0' : number.to_s('F').delete_suffix('.0')
  end
  private_class_method :parse, :choice, :integer, :decimal, :normalize, :decode_state
end
