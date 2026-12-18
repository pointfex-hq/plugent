# frozen_string_literal: true

module Plugent::ShopFieldDefinition
  def self.valid?(data)
    return false unless supported_keys?(data)
    return false unless %w[label meaning].all? { |key| text?(data[key]) } && list?(data['aliases'], 12)

    valid_type?(data) && valid_uses?(data) && valid_scope?(data)
  end

  def self.supported_keys?(data)
    data.is_a?(Hash) && (data.keys - Plugent::ShopFieldRegistry::KEYS).empty?
  end

  def self.valid_type?(data)
    return false unless %w[attribute axis topic].include?(data['kind']) && Plugent::FieldValue::TYPES.include?(data['type'])

    list?(data['choices'], 100) && (data['type'] == 'choice') == data['choices'].any?
  end

  def self.valid_uses?(data)
    return false unless list?(data['uses'], 3) && data['uses'].any? && (data['uses'] - %w[display filter compare]).empty?
    return false unless text?(data.fetch('unit', 'none'))
    return false if data['uses'].include?('compare') && !comparable?(data)

    true
  end

  def self.valid_scope?(data)
    required = { 'shop' => [], 'category' => ['category'], 'item' => ['item_id'], 'variant' => %w[item_id variant_id] }[data['scope']]
    return false unless required == (data.keys & %w[category item_id variant_id]).sort

    required.all? { |key| key == 'category' ? text?(data[key]) : data[key].is_a?(Integer) && data[key].positive? }
  end

  def self.comparable?(data)
    %w[integer decimal].include?(data['type']) && (!data.key?('unit') || Plugent::ShopFieldRegistry::UNITS.key?(data['unit']))
  end

  def self.text?(value)
    value.is_a?(String) && value.length.between?(1, 160) && value.present? && !value.match?(/[[:cntrl:]]/)
  end

  def self.list?(values, limit)
    values.is_a?(Array) && values.size <= limit && values.uniq == values && values.all? { |v| text?(v) }
  end
end
