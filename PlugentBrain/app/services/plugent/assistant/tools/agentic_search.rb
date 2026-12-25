# frozen_string_literal: true

class Plugent::Assistant::Tools::AgenticSearch < Plugent::Assistant::Tools::SearchCatalogue
  MAX_HINT_BYTES = 160
  Eligibility = Plugent::Assistant::Tools::CatalogueEligibility
  SCHEMA = Plugent::Assistant::Tools::SearchCatalogue::SCHEMA.deep_merge(properties: {
    offset: { type: 'integer', minimum: 0, maximum: 2_147_483_647 },
    sort: { type: 'string', enum: %w[price_asc price_desc] },
    attributes: { type: 'array', minItems: 1, maxItems: 8, items: {
      type: 'object', required: %w[field value], properties: {
        field: { type: 'string', minLength: 1, maxLength: Plugent::CatalogueFields::DISPLAY_LABEL_LIMIT }, value: { type: 'string', minLength: 1, maxLength: 200 },
        operator: { type: 'string', enum: %w[equals contains excludes] }
      }
    } }
  }).freeze

  private

  def attribute_scope(scope, account_id, filters)
    return scope if filters.blank?

    keys = Plugent::CatalogueFields::PUBLIC_CUSTOM_FIELDS.index_with { |key| [key] }
    Plugent::Facts.source::ShopField.where(account_id: account_id, publication: 'published').each do |field|
      definition = field.definition
      next unless definition['kind'] == 'attribute' && definition['uses'].include?('display')

      [field.storage_key, definition['label'], Plugent::CatalogueFields.display_label(field)].map { |label| Matching.normalize(label) }.uniq.each do |label|
        (keys[label] ||= []) << field.storage_key
      end
    end
    column = Plugent::Facts.source::CatalogueItem.arel_table[:custom_fields]
    filters.each do |filter|
      matches = keys[Matching.normalize(filter['field'])]
      value = Matching.normalize(filter['value'])
      return unless matches&.one? && value.present?

      key = Arel::Nodes.build_quoted(matches.first)
      raw = Arel::Nodes::InfixOperation.new('->', column, key)
      scope = scope.where(Arel::Nodes::NamedFunction.new('jsonb_typeof', [raw]).in(%w[string number boolean]))
      text = Arel::Nodes::InfixOperation.new('->>', column, key)
      normalized = Plugent::Assistant::Tools::SearchText.normalized(Arel::Nodes::NamedFunction.new('lower', [text]))
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(value)}%"
      predicate = case filter['operator']
                  when 'contains' then normalized.matches(pattern)
                  when 'excludes' then normalized.does_not_match(pattern)
                  else normalized.eq(value)
                  end
      scope = scope.where(normalized.not_eq('')).where(predicate)
    end
    scope
  end

  # Resolve display labels as well as stable keys. An ambiguous label
  # must not select whichever field happened to be imported first.
  def resolve_options(account_id, options)
    return [] if options.blank?

    fields = Plugent::Facts.source::ShopField.where(account_id: account_id, publication: 'published')
    axes = fields.select { |field| field.definition['kind'] == 'axis' && field.definition['uses'].include?('filter') }
    options.map do |pair|
      name = Matching.normalize(pair.fetch('field'))
      keys = Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.select { |key| Matching.normalize(key) == name }
      axes.each do |field|
        keys << field.storage_key if [field.storage_key, Matching.normalize(field.definition['label'])].include?(name)
      end
      [keys.one? ? keys.first : nil, Matching.normalize(pair.fetch('value'))]
    end
  end

  # A category inferred from prose may not exist in this shop. Keep the same
  # snapshot, query vector, budget and eligibility constraints for one retry.
  def search(account_id, query, arguments, vector)
    # An unresolved axis is a filter error, not evidence of an empty catalogue.
    if Array(arguments['variant_options']).any? { |key, value| key.blank? || value.blank? }
      return { ok: false, error: 'unknown_option', message: 'Check the published option key and supply a value.' }
    end
    arguments = arguments.except('variant_options') if arguments['variant_options'] == []
    return { ok: false, error: 'unknown_attribute', message: 'Omit attributes or provide a field and value.' } if arguments['attributes'] == []

    result = page(account_id, query, arguments, vector)
    return result unless result[:ok]
    relaxed = []
    if arguments['category'].present? && query.present? && result.dig(:data, :total_matches) == 0 && result.dig(:data, :coverage_complete)
      relaxed << 'category'
      result = page(account_id, query, arguments.except('category'), vector)
    end
    result.fetch(:data).merge!(filters_relaxed: relaxed, filters_applied: arguments.keys - relaxed - %w[query limit offset sort])
    result
  end

  # Sorted pages only. Never expose a partial value or pick an arbitrary subset of a wide record.
  def add_discovery_hints(rows, items)
    keys = items.flat_map { |item| item.custom_fields.keys }.uniq.grep(/\Af_[a-f0-9]{32}\z/)
    fields = Plugent::CatalogueFields
    definitions = fields.published_definitions(items.first, keys)
    rows.zip(items).each do |row, item|
      row[:sort_price_bdt] = Matching.format_money(item.eligible_sort_price)
      values = fields.public_item_fields(item, definitions: definitions)
      next if values.empty?

      hints = values.transform_keys { |key| definitions[key] ? fields.display_label(definitions[key]) : key }
      hints = values if hints.size != values.size
      row[:attribute_hints] = hints if JSON.generate(hints).bytesize <= MAX_HINT_BYTES
    end
  end

  def page(account_id, query, args, vector)
    base = base_scope(account_id, kind: args['kind'].presence, category: args['category'].presence)
    base = attribute_scope(base, account_id, args['attributes'])
    return { ok: false, error: 'unknown_attribute', message: 'Check published field labels or omit the attribute filter.' } unless base

    scope = Eligibility.apply(base, args)
    offset = args.fetch('offset', 0)
    limit = args.fetch('limit', DEFAULT_LIMIT)
    if query.present?
      # Rank all scoped matches before paging, including spelling and meaning.
      result = Plugent::Assistant::Tools::CatalogueSearchQuery.new(base_scope: scope, max_scan: scope.count, exact_limit: MAX_LIMIT)
                                                            .fetch(query, vector: vector)
      ranked, variants, definitions = ranked_candidates(account_id, result, query)
      scope = scope.where(id: ranked.map(&:id)) if args['sort']
    end

    if args['sort'] || query.blank?
      ordered = args['sort'] ? Eligibility.order_by_price(scope, args) : scope.reorder(:id)
      total = ordered.count(:all)
      selected = ordered.offset(offset).limit(limit).to_a
      variants ||= load_variants(account_id, selected)
    else
      total = ranked.size
      selected = ranked.slice(offset, limit) || []
    end
    response = build_response(selected, variants, total: total, scan_capped: result&.scan_capped || false)
    response[:data][:items].each { |row| row.slice!(:id, :name, :sku, :kind, :category, :variant_count) }
    add_discovery_hints(response[:data][:items], selected) if args['sort'] && selected.any?
    response[:data].merge!(offset: offset, sort: args['sort'] || 'relevance', ranked_count: total)
    response[:data][:next_offset] = offset + selected.size if offset + selected.size < total
    response[:internal_meta] = { matches: match_counts(selected, result, variants, query, definitions) } if result
    response
  end
end
