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
      max_price_bdt: { type: 'integer', minimum: 1, maximum: 9_999_999 },
      variant_options: {
        type: 'array', maxItems: 6,
        items: {
          type: 'object',
          properties: { field: { type: 'string', maxLength: 80 }, value: { type: 'string', maxLength: 120 } },
          required: %w[field value]
        }
      },
      in_stock_only: { type: 'boolean' },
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
      result = load_candidates(account.id, kind: kind, category: category, query: query, filters: arguments)
      variants_by_item = load_variants(account.id, result.items)
      ranked = rank_items(result.items, variants_by_item, query, result.similarity)
      selected = ranked.first(limit)
      build_response(selected, variants_by_item, total: ranked.size, scan_capped: result.scan_capped)
    end
  end

  private

  def load_candidates(account_id, kind:, category:, query:, filters:)
    scope = base_scope(account_id, kind: kind, category: category)
    filters = filters.merge('variant_options' => resolve_options(account_id, filters['variant_options']))
    Plugent::Assistant::Tools::CatalogueSearchQuery.new(
      base_scope: Plugent::Assistant::Tools::CatalogueEligibility.apply(scope, filters),
      max_scan: MAX_SCAN,
      exact_limit: MAX_LIMIT
    ).fetch(query)
  end

  def resolve_options(account_id, options)
    return [] if options.blank?

    definitions = Plugent::Facts.source::ShopField.where(account_id: account_id, publication: 'published')
    options.map do |option|
      field = Matching.normalize(option.fetch('field'))
      key = Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.find { |entry| Matching.normalize(entry) == field }
      key ||= definitions.find_by(storage_key: field)&.storage_key if field.start_with?('f_')
      [key, Matching.normalize(option.fetch('value'))]
    end
  end

  def base_scope(account_id, kind:, category:)
    table = Plugent::Facts.source::CatalogueItem.arel_table
    scope = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id)
    scope = scope.where(kind: kind) if kind
    scope = scope.where(Plugent::Assistant::Tools::SearchText.normalized(table[:category].lower).eq(Matching.normalize(category))) if category
    scope
  end

  def load_variants(account_id, items)
    return {} if items.empty?

    Plugent::Facts.source::CatalogueVariant.where(account_id: account_id, catalogue_item_id: items.map(&:id))
                             .order(:id)
                             .group_by(&:catalogue_item_id)
  end

  # Spelling-only candidates score their similarity (below 1), so they follow every keyword match.
  def rank_items(items, variants_by_item, query, similarity)
    return items if query.blank?

    normalized_query = Matching.normalize(query)
    query_tokens = Matching.tokens(query)
    scored = items.filter_map do |item|
      score = score_item(item, variants_by_item.fetch(item.id, []), normalized_query, query_tokens)
      score = similarity.fetch(item.id, 0) if score.zero?
      [score, item] if score.positive?
    end
    scored.sort_by { |score, item| [-score, item.id] }.map(&:last)
  end

  def score_item(item, variants, normalized_query, query_tokens)
    return 100 if exact_sku_match?(item, normalized_query)

    haystack = item_haystack(item, variants)
    score = 0
    score += 40 if Matching.normalize(item.name).include?(normalized_query)
    score += 20 if haystack.include?(normalized_query)
    score += token_score(haystack, Matching.normalize(item.name), query_tokens)
    score
  end

  def exact_sku_match?(item, normalized_query)
    return false if item.normalized_sku.blank?

    item.normalized_sku == normalized_query || Matching.normalize(item.normalized_sku) == normalized_query
  end

  def item_haystack(item, variants)
    parts = [item.name, item.sku, item.category, item.description]
    parts.concat(Matching.flatten_values(Plugent::CatalogueFields.public_item_fields(item)))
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

  def build_response(selected, variants_by_item, total:, scan_capped:)
    serialized = selected.map { |item| serialize_item(item, variants_by_item.fetch(item.id, [])) }
    sources = selected.map do |item|
      {
        id: item.id, kind: 'catalogue_item', label: item.name, revision: item.revision,
        fields_used: %w[name sku category price stock description custom_fields]
      }
    end
    {
      ok: true,
      data: {
        items: serialized,
        total_matches: scan_capped ? nil : total,
        truncated: scan_capped || total > selected.size,
        coverage_complete: !scan_capped
      },
      sources: sources
    }
  end

  def serialize_item(item, variants)
    visible = variants.count { |v| Plugent::CatalogueFields.public_variant_options(v.options).any? }
    blocked = variants.any? && visible.zero?
    {
      id: item.id, revision: item.revision, kind: item.kind, name: item.name, sku: item.sku,
      category: item.category, price_mode: item.price_mode, price_bdt: blocked ? nil : Matching.format_money(item.price_bdt),
      stock: blocked ? nil : item.stock, stock_state: blocked ? 'unknown' : Matching.stock_state(item.stock),
      variant_count: blocked ? 1 : visible, summary: item.description.to_s.truncate(160)
    }
  end
end
