# frozen_string_literal: true

class Plugent::Assistant::Tools::KnowledgeSearchQuery
  SearchText = Plugent::Assistant::Tools::SearchText
  Matching = Plugent::Assistant::Tools::TextMatching
  MeaningSearch = Plugent::Assistant::Tools::MeaningSearch
  # similarity maps the id of each candidate found only by spelling match to its pg_trgm score.
  # meaning maps the id of each current meaning match to its cosine similarity, nearest first.
  Result = Data.define(:entries, :scan_capped, :similarity, :meaning) do
    def initialize(entries:, scan_capped:, similarity: {}, meaning: {})
      super
    end
  end
  MAX_QUERY_TERMS = 12
  # Knowledge matches become policy references, so a meaning match must be close. Calibrated on T0.2 (B5).
  MEANING_FLOOR = 0.83

  def initialize(account_id:, item:, max_scan:, variant_id: nil)
    @variant_id = variant_id
    @account_id = account_id
    @item = item
    @table = Plugent::Facts.source::KnowledgeEntry.arel_table
    @max_scan = max_scan || applicable_scope.count
  end

  def fetch(query, vector: nil)
    lexical = lexical_result(query)
    meaning = meaning_matches(vector)
    known = lexical.entries.to_set(&:id)
    extra = meaning.map(&:row).reject { |entry| known.include?(entry.id) }
    lexical.with(entries: lexical.entries + extra, meaning: meaning.to_h { |candidate| [candidate.row.id, candidate.similarity] })
  end

  def lexical_result(query)
    raw_terms = extract_terms(query)
    terms = raw_terms.first(MAX_QUERY_TERMS)
    collected, lexical_capped = append_lexical_candidates(terms)
    return Result.new(entries: collected, scan_capped: true) if lexical_capped

    collected, similar_capped, similarity = append_similar_candidates(collected, terms)
    Result.new(entries: collected, scan_capped: similar_capped || raw_terms.size > MAX_QUERY_TERMS, similarity: similarity)
  end

  def scoped_relation(query)
    terms = extract_terms(query).first(MAX_QUERY_TERMS)
    scope = applicable_scope
    return scope.order(:account_id, :id).limit(@max_scan + 1) if terms.empty?

    predicate = terms.size > 1 ? match_all_terms(terms) : match_any_term(terms)
    scope.where(predicate).order(:account_id, :id).limit(@max_scan + 1)
  end

  private

  def meaning_matches(vector)
    return [] unless vector

    candidates = MeaningSearch.candidates(applicable_scope, kind: 'knowledge_entry', vector: vector, floor: MEANING_FLOOR)
    MeaningSearch.current(candidates) { |entry| Plugent::SearchIndex::PublicText.knowledge(entry) }
  end

  def applicable_scope
    scope = Plugent::Facts.source::KnowledgeEntry.eligible_for_assistant(@account_id)
    scope = scope.or(Plugent::KnowledgeScope.for_variant(@account_id, @variant_id)) if @variant_id
    scope.where(scope_predicate)
  end

  def scope_predicate
    shop_wide = @table[:catalogue_item_id].eq(nil).and(@table[:category].eq(nil).or(@table[:category].eq('')))
    return shop_wide unless @item

    applicable = shop_wide.or(@table[:catalogue_item_id].eq(@item.id))
    categories = normalized_category_keys(@item.category)
    return applicable if categories.empty?

    applicable.or(category_scope_predicate(categories))
  end

  def category_scope_predicate(categories)
    trimmed = Arel::Nodes::NamedFunction.new('lower', [Arel::Nodes::NamedFunction.new('btrim', [SearchText.normalized(@table[:category])])])
    quoted = categories.map { |value| Arel::Nodes.build_quoted(value) }
    @table[:catalogue_item_id].eq(nil).and(Arel::Nodes::In.new(trimmed, quoted))
  end

  def normalized_category_keys(category)
    return [] if category.blank?

    normalized = Matching.normalize(category)
    raw = category.to_s.unicode_normalize(:nfkc).downcase.squish
    bangla = normalized.tr(Matching::ASCII_DIGITS, Matching::BANGLA_DIGITS)
    [normalized, raw, bangla].reject(&:blank?).uniq
  end

  def extract_terms(query)
    tokens = Matching.tokens(query)
    return tokens if tokens.any?

    normalized = Matching.normalize(query)
    normalized.present? ? [normalized] : []
  end

  def append_lexical_candidates(terms)
    return [[], false] if terms.empty?

    collected = []
    scan_capped = false
    collected, scan_capped = append_candidates(collected, match_all_terms(terms)) if terms.size > 1
    return [collected, true] if scan_capped

    append_candidates(collected, match_any_term(terms))
  end

  def append_candidates(collected, predicate)
    remaining = @max_scan - collected.size
    scope = applicable_scope.where(predicate)
    scope = scope.where.not(id: collected.map(&:id)) if collected.any?
    return [collected, scope.exists?] if remaining <= 0

    rows = scope.order(:account_id, :id).limit(remaining + 1).to_a
    [collected + rows.first(remaining), rows.size > remaining]
  end

  def append_similar_candidates(collected, terms)
    fuzzy_terms = SearchText.similarity_terms(applicable_scope, terms, collected) { |term| match_term(term) }
    return [collected, false, {}] if fuzzy_terms.empty?

    similarity = SearchText.similarity(fuzzy_terms, similarity_text)
    SearchText.similar_candidates(applicable_scope, @table, similarity, collected: collected, max_scan: @max_scan)
  end

  def similarity_text
    aliases = Arel::Nodes::NamedFunction.new('array_to_string', [@table[:aliases], Arel::Nodes.build_quoted(' ')])
    parts = [Arel::Nodes.build_quoted(' '), @table[:title], aliases, @table[:body]]
    SearchText.normalized(Arel::Nodes::NamedFunction.new('concat_ws', parts))
  end

  def match_all_terms(terms)
    terms.map { |term| match_term(term) }.reduce(:and)
  end

  def match_any_term(terms)
    terms.map { |term| match_term(term) }.reduce(:or)
  end

  def match_term(needle)
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(needle)}%"
    columns = %i[title body kind category].map { |column| SearchText.normalized(@table[column]).matches(pattern) }
    aliases_text = Arel::Nodes::NamedFunction.new('array_to_string', [@table[:aliases], Arel::Nodes.build_quoted(' ')])
    columns << Arel::Nodes::Matches.new(SearchText.normalized(aliases_text), Arel::Nodes.build_quoted(pattern), nil, false)
    columns.reduce(:or)
  end
end
