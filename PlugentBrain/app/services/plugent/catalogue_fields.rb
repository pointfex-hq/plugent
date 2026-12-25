# frozen_string_literal: true

module Plugent::CatalogueFields
  MAX_DETAILS = 100
  ITEM = %w[kind name sku price_mode price_bdt stock status description category custom_fields].freeze
  VARIANT = %w[options price_bdt stock].freeze
  PUBLIC_CUSTOM_FIELDS = Plugent::Templates::DEFINITIONS.values.flat_map { |template| template.fetch(:fields) }.uniq.freeze
  # The reply interpreter also accepts the US spelling for the catalogue colour option.
  PUBLIC_VARIANT_OPTIONS = (PUBLIC_CUSTOM_FIELDS + %w[color]).freeze

  def self.public_custom_fields(fields)
    return {} unless fields.is_a?(Hash)

    fields.slice(*PUBLIC_CUSTOM_FIELDS).select { |_key, value| valid_custom_value?(value) && value.present? }
  end

  def self.published_definitions(item, keys)
    return {} if keys.empty?

    Plugent::Facts.source::ShopField.where(account_id: item.account_id, storage_key: keys, publication: 'published')
                            .index_by(&:storage_key)
  end

  DISPLAY_LABEL_LIMIT = 323

  def self.display_label(field)
    field.definition.values_at('label', 'unit').compact_blank.join(' · ')
  end

  def self.public_item_fields(item, definitions: nil)
    fields = public_custom_fields(item.custom_fields)
    dynamic = item.custom_fields.keys.grep(/\Af_[a-f0-9]{32}\z/)
    return fields if dynamic.empty?

    definitions ||= published_definitions(item, dynamic)
    dynamic.each do |key|
      field = definitions[key]
      next unless field && Plugent::ShopFieldRegistry.displayable?(field, item, item.custom_fields[key])

      fields[key] = field.decode(item.custom_fields[key])
    end
    fields
  end

  def self.public_variant_options(options)
    options.slice(*PUBLIC_VARIANT_OPTIONS, *options.keys.grep(/\Af_[a-f0-9]{32}\z/)).select { |_key, value| value.is_a?(String) && value.present? }
  end

  def self.validate!(body, text_fields: [])
    invalid = text_fields.reject { |field| body[field].nil? || body[field].is_a?(String) }
    invalid << 'price_bdt' unless valid_price?(body['price_bdt'])
    invalid << 'stock' unless valid_stock?(body['stock'])
    invalid << 'custom_fields' unless valid_item_custom_fields?(body)
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', invalid) if invalid.any?
  end

  def self.valid_price?(price)
    price.nil? || Plugent::Money.valid?(price)
  end

  def self.valid_stock?(stock)
    stock.nil? || (stock.is_a?(Integer) && stock.between?(0, 2_147_483_647))
  end

  def self.valid_item_custom_fields?(body)
    return true unless body.key?('custom_fields')

    fields = body['custom_fields']
    fields.is_a?(Hash) && fields.size <= MAX_DETAILS && fields.all? { |key, value| valid_custom_field?(key, value) }
  end

  def self.valid_custom_field?(key, value)
    return true if value.nil? && /\A[a-z][a-z0-9_]{0,39}\z/.match?(key)
    return true if /\Af_[a-f0-9]{32}\z/.match?(key)

    /\A[a-z][a-z0-9_]{0,39}\z/.match?(key) && valid_custom_value?(value) &&
      (key != 'assistant_aliases' || valid_aliases?(value))
  end

  def self.valid_aliases?(value)
    return false unless value.is_a?(String)

    aliases = value.split(/[,;\n]/).map(&:strip).reject(&:empty?)
    aliases.size <= 10 && aliases.all? { |entry| entry.length <= 80 && entry.match?(/[\p{L}\p{N}]/) }
  end

  def self.valid_custom_value?(value)
    value.is_a?(Integer) || (value.is_a?(String) && value.length <= 500)
  end
end
