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

  # time_budget is the turn's remaining seconds. The query is embedded before the read transaction opens.
  def call(arguments:, context:, time_budget: nil)
    query = arguments['query'].to_s.strip
    vector = Plugent::Assistant::Tools::MeaningSearch.query_vector(query, time_budget: time_budget)

    context.with_read_access do |account|
      filters = arguments.dup
      filters['variant_options'] = resolve_options(account.id, arguments['variant_options']) if arguments.key?('variant_options')
      search(account.id, query, filters, vector)
    end
  end

  private

  def search(account_id, query, arguments, vector)
    result = load_candidates(account_id, query: query, filters: arguments, vector: vector)
    ranked, variants_by_item, definitions = ranked_candidates(account_id, result, query)
    selected = ranked.first((arguments['limit'] || DEFAULT_LIMIT).clamp(1, MAX_LIMIT))
    response = build_response(selected, variants_by_item, total: ranked.size, scan_capped: result.scan_capped)
    query.blank? ? response : response.merge(internal_meta: { matches: match_counts(selected, result, variants_by_item, query, definitions) })
  end

  def ranked_candidates(account_id, result, query)
    variants = load_variants(account_id, result.items)
    keys = result.items.flat_map { |row| row.custom_fields.keys } + variants.values.flatten.flat_map { |v| v.options.keys }
    definitions = Plugent::CatalogueFields.published_definitions(result.items.first, keys.uniq.grep(/\Af_[a-f0-9]{32}\z/))
    [rank_items(result, variants, query, definitions), variants, definitions]
  end

  def load_candidates(account_id, query:, filters:, vector:)
    scope = base_scope(account_id, kind: filters['kind'].presence, category: filters['category'].to_s.strip.presence)
    Plugent::Assistant::Tools::CatalogueSearchQuery.new(
      base_scope: Plugent::Assistant::Tools::CatalogueEligibility.apply(scope, filters),
      max_scan: MAX_SCAN,
      exact_limit: MAX_LIMIT
    ).fetch(query, vector: vector)
  end

  def resolve_options(account_id, options)
    return [] if options.blank?

    definitions = Plugent::Facts.source::ShopField.where(account_id: account_id, publication: 'published')
    options.map do |option|
      field = Matching.normalize(option.fetch('field'))
      key = Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.find { |entry| Matching.normalize(entry) == field }
      if field.start_with?('f_')
        definition = definitions.find_by(storage_key: field)&.definition
        key = field if definition && definition['kind'] == 'axis' && definition['uses'].include?('filter')
      end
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

  # Meaning matches merge with the keyword order by rank. An exact SKU match always stays first.
  def rank_items(result, variants_by_item, query, definitions)
    return result.items if query.blank?

    lexical = lexical_order(result, variants_by_item, query, definitions)
    return lexical if result.meaning.empty?

    normalized_query = Matching.normalize(query)
    pinned, rest = lexical.partition { |item| exact_sku_match?(item, normalized_query) }
    by_id = result.items.index_by(&:id)
    meaning = result.meaning.keys.filter_map { |id| by_id[id] } - pinned
    pinned + Plugent::Assistant::Tools::RankFusion.merge(rest, meaning)
  end

  # Spelling-only candidates score their similarity (below 1), so they follow every keyword match.
  def lexical_order(result, variants_by_item, query, definitions)
    normalized_query = Matching.normalize(query)
    query_tokens = Matching.tokens(query)
    scored = result.items.filter_map do |item|
      score = score_item(item, variants_by_item.fetch(item.id, []), normalized_query, query_tokens, definitions)
      score = result.similarity.fetch(item.id, 0) if score.zero?
      [score, item] if score.positive?
    end
    scored.sort_by { |score, item| [-score, item.id] }.map(&:last)
  end

  def match_counts(items, result, variants_by_item, query, definitions)
    normalized_query = Matching.normalize(query)
    query_tokens = Matching.tokens(query)
    kinds = items.map do |item|
      if exact_sku_match?(item, normalized_query)
        :exact
      elsif score_item(item, variants_by_item.fetch(item.id, []), normalized_query, query_tokens, definitions).positive?
        :keyword
      elsif result.similarity.key?(item.id)
        :spelling
      else
        :meaning
      end
    end
    Plugent::Assistant::Tools::SearchText.match_counts(kinds)
  end

  def score_item(item, variants, normalized_query, query_tokens, definitions)
    return 100 if exact_sku_match?(item, normalized_query)

    haystack = item_haystack(item, variants, definitions)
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

  def item_haystack(item, variants, definitions)
    parts = [item.name, item.sku, item.category, item.description]
    fields = Plugent::CatalogueFields.public_item_fields(item, definitions: definitions)
    fields.each do |key, value|
      parts << (definitions[key]&.definition&.fetch('label') || key)
      parts << value
    end
    parts << item.custom_fields['assistant_aliases'] if item.custom_fields.is_a?(Hash)
    variants.each do |variant|
      Plugent::CatalogueFields.public_variant_options(variant.options).each do |key, value|
        parts << definitions[key].definition['label'] if definitions[key]
        parts << value
      end
    end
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
