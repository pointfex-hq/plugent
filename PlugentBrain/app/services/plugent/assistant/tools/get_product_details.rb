# frozen_string_literal: true

class Plugent::Assistant::Tools::GetProductDetails
  Matching = Plugent::Assistant::Tools::TextMatching
  VARIANT_LIMIT = 20

  SCHEMA = {
    type: 'object',
    properties: {
      item_id: { type: 'integer', minimum: 1 },
      sku: { type: 'string', maxLength: 80 }
    },
    required: []
  }.freeze

  def call(arguments:, context:)
    item_id = arguments['item_id']
    sku = arguments['sku'].to_s.strip.presence
    return { ok: false, error: 'missing_identifier', message: 'Provide either item_id or sku.' } unless item_id || sku

    context.with_read_access do |account|
      item = find_item(account.id, item_id: item_id, sku: sku)
      return { ok: true, data: { found: false, item: nil }, sources: [] } unless item

      variants = Plugent::CatalogueVariant.where(account_id: account.id, catalogue_item_id: item.id)
                                          .order(:id).limit(VARIANT_LIMIT).to_a
      build_response(item, variants)
    end
  end

  private

  def find_item(account_id, item_id:, sku:)
    scope = Plugent::CatalogueItem.where(account_id: account_id, status: 'visible')
    return scope.find_by(id: item_id) if item_id

    scope.find_by(normalized_sku: Matching.normalize(sku))
  end

  def build_response(item, variants)
    serialized = {
      id: item.id, revision: item.revision, kind: item.kind, name: item.name, sku: item.sku,
      category: item.category, description: item.description.to_s.truncate(1200),
      custom_fields: Plugent::CatalogueFields.public_custom_fields(item.custom_fields),
      price_mode: item.price_mode, price_bdt: Matching.format_money(item.price_bdt),
      stock: item.stock, stock_state: Matching.stock_state(item.stock),
      variants: variants.filter_map { |variant| serialize_variant(variant, item) }
    }
    source = {
      id: item.id, kind: 'catalogue_item', label: item.name, revision: item.revision,
      fields_used: %w[name sku description custom_fields price stock variants]
    }
    { ok: true, data: { found: true, item: serialized }, sources: [source] }
  end

  def serialize_variant(variant, item)
    options = Plugent::CatalogueFields.public_variant_options(variant.options)
    return if options.empty?

    effective_price = variant.price_bdt.nil? ? item.price_bdt : variant.price_bdt
    {
      id: variant.id, catalogue_item_id: variant.catalogue_item_id, revision: variant.revision, options: options,
      price_bdt: Matching.format_money(variant.price_bdt),
      effective_price_bdt: Matching.format_money(effective_price),
      stock: variant.stock, stock_state: Matching.stock_state(variant.stock)
    }
  end
end
