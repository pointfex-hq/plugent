# frozen_string_literal: true

class Plugent::Assistant::Tools::CalculateQuote
  MAX_LINES = 5
  MAX_QUANTITY = 99
  SCHEMA = {
    type: 'object',
    properties: {
      lines: {
        type: 'array', minItems: 1, maxItems: MAX_LINES,
        items: {
          type: 'object',
          properties: {
            item_id: { type: 'integer', minimum: 1 },
            variant_id: { type: 'integer', minimum: 1 },
            quantity: { type: 'integer', minimum: 1, maximum: MAX_QUANTITY }
          },
          required: %w[item_id quantity]
        }
      },
      location: { type: 'string', maxLength: 120 },
      currency: { type: 'string', enum: ['BDT'] }
    },
    required: ['lines']
  }.freeze

  def call(arguments:, context:)
    return failure('unsupported_currency') unless arguments.fetch('currency', 'BDT') == 'BDT'

    lines = combine(arguments['lines'])
    return failure('invalid_quote_lines') unless lines

    context.with_read_access(isolation: :repeatable_read) do |account|
      calculate(account.id, lines, arguments['location'].to_s.strip.presence)
    end
  end

  private

  def combine(raw)
    return unless valid_lines?(raw)

    grouped = raw.group_by { |line| line.values_at('item_id', 'variant_id') }.transform_values { |lines| lines.sum { |line| line.fetch('quantity') } }
    grouped if grouped.values.all? { |quantity| quantity <= MAX_QUANTITY }
  end

  def valid_lines?(raw)
    raw.is_a?(Array) && raw.size.between?(1, MAX_LINES) && raw.all? { |line| valid_line?(line) }
  end

  def valid_line?(line)
    line.is_a?(Hash) && valid_id?(line['item_id']) && (line['variant_id'].nil? || valid_id?(line['variant_id'])) &&
      line['quantity'].is_a?(Integer) && line['quantity'].between?(1, MAX_QUANTITY)
  end

  def valid_id?(id) = Plugent::AssistantContext.valid_account_id?(id)

  def calculate(account_id, grouped, location)
    rows = grouped.map { |(item_id, variant_id), quantity| verified_line(account_id, item_id, variant_id, quantity) }
    rejected = rows.find { |row| row.is_a?(String) }
    return failure(rejected) if rejected

    priced_quote(account_id, rows, delivery_for(account_id, rows, location), location)
  end

  def priced_quote(account_id, rows, delivery, location)
    subtotal = rows.sum { |row| row.fetch(:subtotal) }
    fee = delivery.dig(:data, :fee_bdt)
    offer = Plugent::Assistant::CartOffer.current(account_id, subtotal)
    discount = offer.fetch(:discount)
    total = subtotal - discount + BigDecimal(fee) if fee && !offer[:unresolved]
    {
      ok: true,
      data: { currency: 'BDT', discount_bdt: Plugent::Money.format(discount), offer_unresolved: !!offer[:unresolved],
              lines: rows.pluck(:line), subtotal_bdt: Plugent::Money.format(subtotal), delivery_fee_bdt: fee,
              total_bdt: (Plugent::Money.format(total) if total), needs_location: delivery.dig(:data, :needs_location) == true },
      sources: (rows.flat_map { |row| row.fetch(:sources) } + delivery.fetch(:sources) + Array.wrap(offer[:source])).uniq,
      internal_meta: quote_internal_meta(account_id, rows).merge(location: location, offer: offer[:source]&.fetch(:id),
                                                                offer_expires_at: offer[:expires_at])
    }
  end

  def quote_internal_meta(account_id, rows)
    {
      account_id: account_id,
      items: rows.map { |row| row.fetch(:item_meta) }.uniq { |entry| entry[:id] },
      variants: rows.filter_map { |row| row[:variant_meta] }.uniq { |entry| entry[:id] }
    }
  end

  def verified_line(account_id, item_id, variant_id, quantity)
    item = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id).find_by(id: item_id)
    return 'item_unavailable' unless item
    return 'price_unavailable' unless item.price_mode == 'fixed'

    variant = resolve_variant(account_id, item_id, variant_id)
    return variant if variant.is_a?(String)

    stock = variant ? variant.stock : item.stock
    return 'availability_unknown' if stock.nil?
    return 'quantity_unavailable' if stock < quantity

    line_payload(item, variant, quantity)
  end

  def resolve_variant(account_id, item_id, variant_id)
    variants = Plugent::Facts.source::CatalogueVariant.where(account_id: account_id, catalogue_item_id: item_id)
    return variants.exists? ? 'variant_required' : nil unless variant_id

    variant = variants.find_by(id: variant_id)
    public_variant?(variant) ? variant : 'variant_unavailable'
  end

  def public_variant?(variant)
    variant && Plugent::CatalogueFields.public_variant_options(variant.options).any?
  end

  def line_payload(item, variant, quantity)
    unit_price = variant&.price_bdt || item.price_bdt
    return 'price_unavailable' unless unit_price

    subtotal = unit_price * quantity
    sources = [source(item, 'catalogue_item', %w[name price_bdt stock])]
    sources << source(variant, 'variant', %w[options price_bdt stock]) if variant
    { line: { item_id: item.id, variant_id: variant&.id, quantity: quantity, unit_price_bdt: Plugent::Money.format(unit_price),
              subtotal_bdt: Plugent::Money.format(subtotal) }, subtotal: subtotal, sources: sources,
      item_meta: item_meta_for(item, variant), variant_meta: variant_meta_for(item, variant) }
  end

  def item_meta_for(item, variant)
    meta = { id: item.id, revision: item.revision, name: item.name, sku: item.sku }
    return meta unless variant

    options = Plugent::Facts.source::CatalogueVariant.where(account_id: item.account_id, catalogue_item_id: item.id).pluck(:options)
    return meta if options.any? { |entry| Plugent::CatalogueFields.public_variant_options(entry).keys.intersect?(%w[color colour]) }

    fields = Plugent::CatalogueFields.public_custom_fields(item.custom_fields).slice('color', 'colour')
    meta.merge(product_colour_only: true, custom_fields: fields)
  end

  def variant_meta_for(item, variant)
    return unless variant

    { id: variant.id, revision: variant.revision, item_id: item.id,
      options: Plugent::CatalogueFields.public_variant_options(variant.options) }
  end

  def source(record, kind, fields)
    label = kind == 'variant' ? Plugent::CatalogueFields.public_variant_options(record.options).values.join(' / ') : record.name
    { id: record.id, kind: kind, label: label, revision: record.revision, fields_used: fields }
  end

  def delivery_for(account_id, rows, location)
    setting = Plugent::Facts.source::BusinessSetting.find_by(account_id: account_id)
    fee = delivery_reader.read_setting(setting, location)
    items = rows.map { |row| row.dig(:line, :item_id) }
    # A published delivery policy may qualify the configured fee.
    Plugent::Assistant::DeliveryPolicyEligibility.qualifying_policies?(account_id: account_id, item_ids: items) ? fee.merge(data: {}) : fee
  end

  def delivery_reader = Plugent::Assistant::Tools::GetDeliveryFee.new

  def failure(code) = { ok: false, error: code, sources: [] }
end
