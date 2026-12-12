# frozen_string_literal: true

class Plugent::Assistant::Tools::SearchCatalogue
  Matching = Plugent::Assistant::Tools::TextMatching
  MAX_SCAN = 200
  DEFAULT_LIMIT = 5
  MAX_LIMIT = 10

  SCHEMA = {
    type: 'object',
    properties: {
      query: { type: 'string', maxLength: 120 },
      category: { type: 'string', maxLength: 100 },
      kind: { type: 'string', enum: %w[product service] },
      limit: { type: 'integer', minimum: 1, maximum: MAX_LIMIT }
    },
    required: []
  }.freeze

  def call(arguments:, context:)
    limit = (arguments['limit'] || DEFAULT_LIMIT).clamp(1, MAX_LIMIT)
    query = arguments['query'].to_s.strip
    category = arguments['category'].to_s.strip.presence
    kind = arguments['kind'].presence

    context.with_read_access do |account|
      items = load_candidates(account.id, kind: kind, category: category)
      variants_by_item = load_variants(account.id, items)
      ranked = rank_items(items, variants_by_item, query)
      selected = ranked.first(limit)
      build_response(selected, variants_by_item, total: ranked.size)
    end
  end

  private

  def load_candidates(account_id, kind:, category:)
    scope = Plugent::CatalogueItem.where(account_id: account_id, status: 'visible')
    scope = scope.where(kind: kind) if kind
    scope = scope.where('LOWER(category) = ?', Matching.normalize(category)) if category
    scope.order(:id).limit(MAX_SCAN).to_a
  end

  def load_variants(account_id, items)
    return {} if items.empty?

    Plugent::CatalogueVariant.where(account_id: account_id, catalogue_item_id: items.map(&:id))
                             .order(:id).select { |variant| Plugent::CatalogueFields.public_variant_options(variant.options).any? }
                             .group_by(&:catalogue_item_id)
  end

  def rank_items(items, variants_by_item, query)
    return items if query.blank?

    normalized_query = Matching.normalize(query)
    query_tokens = Matching.tokens(query)
    scored = items.filter_map do |item|
      score = score_item(item, variants_by_item.fetch(item.id, []), normalized_query, query_tokens)
      [score, item] if score.positive?
    end
    scored.sort_by { |score, item| [-score, item.id] }.map(&:last)
  end

  def score_item(item, variants, normalized_query, query_tokens)
    return 100 if item.normalized_sku.present? && item.normalized_sku == normalized_query

    haystack = item_haystack(item, variants)
    score = 0
    score += 40 if Matching.normalize(item.name).include?(normalized_query)
    score += 20 if haystack.include?(normalized_query)
    score += token_score(haystack, Matching.normalize(item.name), query_tokens)
    score
  end

  def item_haystack(item, variants)
    parts = [item.name, item.sku, item.category, item.description]
    parts.concat(Matching.flatten_values(Plugent::CatalogueFields.public_custom_fields(item.custom_fields)))
    parts << item.custom_fields['assistant_aliases'] if item.custom_fields.is_a?(Hash)
    variants.each { |variant| parts.concat(Plugent::CatalogueFields.public_variant_options(variant.options).values) }
    Matching.normalize(parts.compact.join(' '))
  end

  def token_score(haystack, normalized_name, query_tokens)
    return 0 if query_tokens.empty?

    haystack_tokens = Matching.tokens(haystack)
    query_tokens.sum do |token|
      if normalized_name.include?(token)
        12
      elsif haystack_tokens.include?(token) || haystack.include?(token)
        6
      else
        0
      end
    end
  end

  def build_response(selected, variants_by_item, total:)
    serialized = selected.map { |item| serialize_item(item, variants_by_item.fetch(item.id, [])) }
    sources = selected.map do |item|
      {
        id: item.id, kind: 'catalogue_item', label: item.name, revision: item.revision,
        fields_used: %w[name sku category price stock description custom_fields]
      }
    end
    { ok: true, data: { items: serialized, total_matches: total, truncated: total > selected.size }, sources: sources }
  end

  def serialize_item(item, variants)
    {
      id: item.id, revision: item.revision, kind: item.kind, name: item.name, sku: item.sku,
      category: item.category, price_mode: item.price_mode, price_bdt: Matching.format_money(item.price_bdt),
      stock: item.stock, stock_state: Matching.stock_state(item.stock),
      variant_count: variants.size, summary: item.description.to_s.truncate(160)
    }
  end
end
