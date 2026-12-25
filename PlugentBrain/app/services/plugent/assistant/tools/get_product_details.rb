# frozen_string_literal: true

class Plugent::Assistant::Tools::GetProductDetails
  Matching = Plugent::Assistant::Tools::TextMatching
  MAX_SCAN = 50
  VARIANT_LIMIT = 20
  MAX_PAYLOAD_BYTES = 3_200

  SCHEMA = {
    type: 'object',
    properties: {
      item_id: { type: 'integer', minimum: 1 },
      sku: { type: 'string', maxLength: 80 },
      fields: { type: 'array', maxItems: 12, items: { type: 'string', maxLength: 160 } },
      cursor: { type: 'string', maxLength: 80 },
      variant_query: { type: 'string', maxLength: 80 }
    },
    required: []
  }.freeze

  def call(arguments:, context:)
    item_id = arguments['item_id']
    sku = arguments['sku'].to_s.strip.presence
    variant_query = variant_filter(arguments)
    return { ok: false, error: 'missing_identifier', message: 'Provide either item_id or sku.' } unless item_id || sku

    context.with_read_access do |account|
      item = find_item(account.id, item_id: item_id, sku: sku)
      return { ok: true, data: { found: false, item: nil }, sources: [] } unless item

      variants = load_eligible_variants(account.id, item)
      build_response(item, variants, arguments, variant_query: variant_query)
    end
  end

  private

  def find_item(account_id, item_id:, sku:)
    scope = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id)
    scope = scope.where(id: item_id) if item_id
    scope = scope.where(normalized_sku: sku.unicode_normalize(:nfkc).downcase) if sku
    scope.first
  end

  def load_eligible_variants(account_id, item)
    Plugent::Facts.source::CatalogueVariant.where(account_id: account_id, catalogue_item_id: item.id)
                             .order(:account_id, :id).limit(MAX_SCAN)
                             .filter_map { |variant| serialize_variant(variant, item) }
  end

  def build_response(item, eligible_variants, arguments, variant_query:)
    matched = select_variants(eligible_variants, variant_query)
    total = eligible_variants.size
    total = 1 if total.zero? && Plugent::Facts.source::CatalogueVariant.exists?(account_id: item.account_id, catalogue_item_id: item.id)
    names = {}
    response = base_response(item, total, matched.size, variant_query: variant_query) do |field|
      names[field.storage_key] = field.definition['label']
    end
    keys = matched.flat_map { |entry| entry[:options].keys }.uniq.grep(/\Af_[a-f0-9]{32}\z/)
    if keys.any?
      definitions = Plugent::Facts.source::ShopField.where(account_id: item.account_id, publication: 'published', storage_key: keys)
      response[:data][:item][:option_labels] = definitions.to_h { |field| [field.storage_key, field.definition['label']] }
    end
    response[:data][:item].merge!(price_bdt: nil, stock: nil, stock_state: 'unknown') if total.positive? && eligible_variants.empty?
    page = Plugent::Assistant::Tools::DetailPage.new(response, item, arguments, recover_fields: recover_fields?, names: names)
    return { ok: false, error: 'stale_cursor', sources: [] } unless page.apply(matched)

    packed = fit_variants(response, matched.drop(page.variant_offset).first(VARIANT_LIMIT))
    response[:data][:item][:variants] = packed
    response[:data][:item][:variants_truncated] = page.variant_offset + packed.size < matched.size
    page.finish(packed.size)
    if response.to_json.bytesize > MAX_PAYLOAD_BYTES || !page.progress?(packed.size)
      return { ok: false, error: 'tool_result_too_large', message: 'Select specific fields or narrow the option query.' }
    end
    response
  end

  def recover_fields?
    false
  end

  def variant_filter(arguments)
    arguments['variant_query'].to_s.strip.presence
  end

  def select_variants(eligible_variants, variant_query)
    return eligible_variants unless variant_query

    Plugent::Assistant::Tools::VariantQueryFilter.new(variant_query).filter(eligible_variants)
  end

  def base_response(item, total_variants, matched_count, variant_query:)
    serialized = {
      id: item.id, revision: item.revision, kind: item.kind, name: item.name, sku: item.sku,
      category: item.category, description: nil,
      custom_fields: Plugent::CatalogueFields.public_item_fields(item),
      price_mode: item.price_mode, price_bdt: Matching.format_money(item.price_bdt),
      stock: item.stock, stock_state: Matching.stock_state(item.stock),
      total_variants: total_variants, variants_truncated: false, variants: []
    }
    keys = serialized[:custom_fields].keys.grep(/\Af_[a-f0-9]{32}\z/)
    if keys.any?
      definitions = Plugent::Facts.source::ShopField.where(account_id: item.account_id, publication: 'published', storage_key: keys)
      serialized[:field_labels] = definitions.to_h do |field|
        yield field if block_given?
        [field.storage_key, Plugent::CatalogueFields.display_label(field)]
      end
    end
    if variant_query
      serialized[:variant_query_applied] = true
      serialized[:matched_variants] = matched_count
      serialized[:variant_ambiguous] = matched_count > 1
    end
    { ok: true, data: { found: true, item: serialized }, sources: [item_source(item)] }
  end

  def item_source(item)
    {
      id: item.id, kind: 'catalogue_item', label: item.name, revision: item.revision,
      fields_used: %w[name sku description custom_fields price stock variants]
    }
  end

  def fit_variants(response, candidates)
    packed = []
    candidates.each do |variant|
      response[:data][:item][:variants] = packed + [variant]
      break if JSON.generate(response).bytesize > MAX_PAYLOAD_BYTES - 64

      packed << variant
    end
    packed
  end

  def serialize_variant(variant, item)
    options = Plugent::CatalogueFields.public_variant_options(variant.options)
    return if options.empty?

    effective_price = variant.price_bdt.nil? ? item.price_bdt : variant.price_bdt
    {
      id: variant.id, catalogue_item_id: variant.catalogue_item_id, revision: variant.revision, options: options,
      custom_fields: variant.published_fields, price_bdt: Matching.format_money(variant.price_bdt),
      effective_price_bdt: Matching.format_money(effective_price),
      stock: variant.stock, stock_state: Matching.stock_state(variant.stock)
    }
  end
end
