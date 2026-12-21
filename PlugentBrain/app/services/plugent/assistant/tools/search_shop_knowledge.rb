# frozen_string_literal: true

class Plugent::Assistant::Tools::SearchShopKnowledge
  Matching = Plugent::Assistant::Tools::TextMatching
  MAX_SCAN = 100
  DEFAULT_LIMIT = 3
  MAX_LIMIT = 5

  SCHEMA = {
    type: 'object',
    properties: {
      query: { type: 'string', minLength: 1, maxLength: 160 },
      item_id: { type: 'integer', minimum: 1 },
      variant_id: { type: 'integer', minimum: 1 },
      full_body: { type: 'boolean' },
      limit: { type: 'integer', minimum: 1, maximum: MAX_LIMIT }
    },
    required: ['query']
  }.freeze

  # time_budget is the turn's remaining seconds. The query is embedded before the read transaction opens.
  def call(arguments:, context:, time_budget: nil)
    full_body = arguments['full_body'] == true
    return { ok: false, error: 'full_source_disabled', sources: [] } if full_body && ENV['PLUGENT_FULL_KNOWLEDGE_READS'] != 'true'
    query = arguments['query'].to_s.strip
    limit = (arguments['limit'] || DEFAULT_LIMIT).clamp(1, MAX_LIMIT)
    item_id = arguments['item_id']
    vector = Plugent::Assistant::Tools::MeaningSearch.query_vector(query, time_budget: time_budget)

    context.with_read_access do |account|
      item = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account.id).find_by(id: item_id) if item_id
      variant_id = arguments['variant_id']
      variant = Plugent::Facts.source::CatalogueVariant.find_by(account_id: account.id, catalogue_item_id: item.id, id: variant_id) if item && variant_id
      next { ok: false, error: 'invalid_scope', sources: [] } if (item_id && !item) || (variant_id && !variant)

      result = load_candidates(account.id, item: item, query: query, variant_id: variant_id, vector: vector)
      ranked = rank_entries(result, query, item)
      selected = ranked.first(limit)
      build_response(selected, item, variant, coverage_complete: !result.scan_capped && ranked.size <= limit, full_body: full_body)
        .merge(internal_meta: { matches: match_counts(selected, result, query, item) })
    end
  end

  private

  def load_candidates(account_id, item:, query:, variant_id:, vector:)
    Plugent::Assistant::Tools::KnowledgeSearchQuery.new(
      account_id: account_id,
      item: item,
      variant_id: variant_id, max_scan: MAX_SCAN
    ).fetch(query, vector: vector)
  end

  # Spelling-only candidates score their similarity (below 1), so they follow every keyword match.
  # Meaning matches then merge with that order by rank.
  def rank_entries(result, query, item)
    by_id = result.entries.index_by(&:id)
    meaning = result.meaning.keys.filter_map { |id| by_id[id] }.select { |entry| applicable?(entry, item) }
    Plugent::Assistant::Tools::RankFusion.merge(lexical_order(result, query, item), meaning)
  end

  def lexical_order(result, query, item)
    normalized_query = Matching.normalize(query)
    query_tokens = Matching.tokens(query)
    scored = result.entries.filter_map do |entry|
      next unless applicable?(entry, item)

      score = score_entry(entry, normalized_query, query_tokens, item)
      score = result.similarity.fetch(entry.id, 0) if score.zero?
      [score, entry] if score.positive?
    end
    scored.sort_by { |score, entry| [-score, entry.id] }.map(&:last)
  end

  def match_counts(entries, result, query, item)
    normalized_query = Matching.normalize(query)
    query_tokens = Matching.tokens(query)
    kinds = entries.map do |entry|
      if score_entry(entry, normalized_query, query_tokens, item).positive?
        :keyword
      elsif result.similarity.key?(entry.id)
        :spelling
      else
        :meaning
      end
    end
    Plugent::Assistant::Tools::SearchText.match_counts(kinds)
  end

  def applicable?(entry, item)
    return true if entry.catalogue_item_id.nil? && entry.category.blank?
    return false unless item
    return true if entry.catalogue_item_id == item.id

    entry.catalogue_item_id.nil? && item.category.present? &&
      Matching.normalize(entry.category) == Matching.normalize(item.category)
  end

  def score_entry(entry, normalized_query, query_tokens, item)
    title = Matching.normalize(entry.title)
    body = Matching.normalize(entry.body)
    aliases = Matching.normalize(Array(entry.aliases).join(' '))
    haystack = [title, body, aliases, entry.kind, entry.category].compact.join(' ')

    score = 0
    score += 40 if title.include?(normalized_query) || aliases.include?(normalized_query)
    score += 20 if body.include?(normalized_query)
    score += token_overlap_score(title, aliases, haystack, query_tokens)
    score += scope_bonus(entry, item) if score.positive?
    score
  end

  def token_overlap_score(title, aliases, haystack, query_tokens)
    query_tokens.sum do |token|
      if title.include?(token) || aliases.include?(token)
        12
      elsif haystack.include?(token)
        6
      else
        0
      end
    end
  end

  def scope_bonus(entry, item)
    return 15 if item && entry.catalogue_item_id == item.id
    return 8 if item && entry.category.present?

    0
  end

  def scope_label(entry, item, variant)
    return entry.category unless entry.catalogue_item_id
    return item.name unless entry.variant_id

    [item.name, *Plugent::CatalogueFields.public_variant_options(variant.options).values].join(' · ')
  end

  def build_response(entries, item, variant, coverage_complete:, full_body: false)
    serialized = entries.map do |entry|
      {
        id: entry.id, revision: entry.revision, kind: entry.kind, title: entry.title,
        **body_fields(entry, full_body), category: entry.category,
        conditions: entry.conditions, exceptions: entry.exceptions, starts_at: entry.starts_at&.iso8601,
        variant_id: entry.variant_id, topic_id: entry.topic_id,
        scope_label: scope_label(entry, item, variant),
        catalogue_item_id: entry.catalogue_item_id, timed_offer: entry.timed_offer,
        expires_at: entry.expires_at&.iso8601
      }
    end
    sources = entries.map do |entry|
      { id: entry.id, kind: 'faq', label: entry.title, revision: entry.revision, fields_used: %w[title body] }
    end
    data = { entries: serialized, ambiguous: entries.many? || !coverage_complete, coverage_complete: coverage_complete }
    { ok: true, data: data, sources: sources }
  end

  def body_fields(entry, full_body)
    { body: full_body ? entry.body : entry.body.to_s.truncate(800), body_complete: full_body || entry.body.length <= 800 }
  end
end
