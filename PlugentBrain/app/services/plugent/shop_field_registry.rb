# frozen_string_literal: true

module Plugent::ShopFieldRegistry
  DEFAULTS = { 'aliases' => [], 'kind' => 'attribute', 'scope' => 'shop', 'uses' => ['display'], 'choices' => [] }.freeze
  KEYS = (DEFAULTS.keys + %w[label meaning type unit category item_id variant_id]).freeze
  UNITS = { 'mm' => ['length', 1], 'cm' => ['length', 10], 'm' => ['length', 1000],
            'g' => ['mass', 1], 'kg' => ['mass', 1000], 'ml' => ['volume', 1], 'l' => ['volume', 1000] }.freeze

  def self.define!(account, **attributes)
    definition = DEFAULTS.merge(attributes.stringify_keys)
    Plugent::ShopField.create!(account_id: account.id, storage_key: "f_#{SecureRandom.hex(16)}", definition: definition)
  end

  def self.partition(item, input, reviewed: nil)
    previous = previous_entries(item)
    input = merged_fields(item, previous, input)
    definitions = Plugent::ShopField.where(account_id: item.account_id, storage_key: input.keys).index_by(&:storage_key)
    keys = (Plugent::CatalogueFields::PUBLIC_CUSTOM_FIELDS + ['assistant_aliases']) - definitions.keys
    projected = input.slice(*keys)
    stored = storage(previous, input, keys, definitions)

    definitions.each_value do |field|
      key = field.storage_key
      context = { previous: previous, reviewed: Array(reviewed).include?(key), item: item }
      write_value(field, input[key], context, stored, projected)
    end
    normalize_template!(projected)
    [stored, projected]
  end

  def self.merged_fields(item, previous, input)
    prior = previous.fetch('legacy', {}).merge(item.custom_fields_in_database || {}).merge(previous.fetch('values', {}))
    merged = prior.merge(input).compact
    raise ArgumentError if merged.size > Plugent::CatalogueFields::MAX_DETAILS

    merged
  end

  def self.storage(previous, input, keys, definitions)
    legacy = input.except(*keys, *definitions.keys)
    raise ArgumentError if legacy.keys.grep(/\Af_[a-f0-9]{32}\z/).any?

    seen = previous.fetch('seen', {}).merge(definitions.keys.index_with(true))
    { 'legacy' => legacy, 'values' => {}, 'approvals' => {}, 'seen' => seen, 'reviewed' => previous.fetch('reviewed', {}).dup }
  end

  def self.previous_entries(item)
    item.persisted? ? Plugent::ItemFieldValue.for_item(item).entries : {}
  end

  def self.write_value(field, raw, context, stored, projected)
    key = field.storage_key
    raise ArgumentError unless field.definition['kind'] == 'attribute'

    previous = context[:previous]
    value = previous.dig('values', key)
    decoded = value.eql?(raw) && !context[:reviewed] ? raw : field.decode(raw)
    require_current_review!(context, stored, key, decoded)
    stored['values'][key] = decoded
    return unless displayable?(field, context[:item], decoded)
    return unless approved?(field, previous, context[:reviewed])

    stored['approvals'][key] = field.value_revision
    projected[key] = decoded
  end

  def self.require_current_review!(context, stored, key, decoded)
    if context[:reviewed]
      stored['reviewed'][key] = true
    elsif stored['reviewed'][key] && !context[:previous].dig('values', key).eql?(decoded)
      raise ArgumentError
    end
  end

  def self.approved?(field, previous, reviewed)
    key = field.storage_key
    return true if reviewed || previous.dig('approvals', key) == field.value_revision

    !previous.dig('seen', key) && !previous.fetch('values', {}).key?(key) && !previous.fetch('legacy', {}).key?(key)
  end

  def self.displayable?(field, item, value)
    field.publication == 'published' && field.definition['uses'].include?('display') &&
      applies?(field, item) && value != '' && !value.is_a?(Hash)
  end

  def self.normalize_template!(fields)
    fields.each do |key, value|
      range = Plugent::Templates::INTEGER_FIELDS[key]
      next unless range && value != ''

      number = Plugent::FieldValue.decode('integer', value)
      raise ArgumentError unless range.cover?(number)

      fields[key] = number
    end
  end

  def self.applies?(field, item, variant: nil)
    return false unless field.account_id == item.account_id

    data = field.definition
    case data['scope']
    when 'shop' then true
    when 'category' then item.category == data['category']
    when 'item' then item.id == data['item_id']
    when 'variant'
      variant_matches?(data, item, variant)
    end
  end

  def self.variant_matches?(data, item, variant)
    variant && variant.account_id == item.account_id && variant.catalogue_item_id == item.id &&
      item.id == data['item_id'] && variant.id == data['variant_id']
  end

  def self.convert(value, from:, to:)
    source, target = UNITS.values_at(from, to)
    raise ArgumentError unless source && target && source.first == target.first

    BigDecimal(Plugent::FieldValue.decode('decimal', value)) * source.last / target.last
  end
end
