# frozen_string_literal: true

module Plugent::CatalogueFields
  ITEM = %w[kind name sku price_mode price_bdt stock status description category custom_fields].freeze
  VARIANT = %w[options price_bdt stock].freeze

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
    fields.is_a?(Hash) && fields.size <= 20 && fields.all? do |key, value|
      /\A[a-z][a-z0-9_]{0,39}\z/.match?(key) && valid_custom_value?(value) &&
        (key != 'assistant_aliases' || valid_aliases?(value))
    end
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
