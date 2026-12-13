# frozen_string_literal: true

class Plugent::Assistant::Tools::CatalogueSearchQuery
  Matching = Plugent::Assistant::Tools::TextMatching
  Result = Data.define(:items, :scan_capped)
  MAX_QUERY_TERMS = 12
  PUBLIC_JSON_TYPES = %w[string number].freeze

  def initialize(base_scope:, max_scan:, exact_limit:)
    @base_scope = base_scope
    @max_scan = max_scan
    @exact_limit = exact_limit
    @items_table = Plugent::CatalogueItem.arel_table
    @variants_table = Plugent::CatalogueVariant.arel_table
  end

  def fetch(query)
    return fetch_unfiltered if query.blank?

    collected = fetch_exact_sku(query)
    raw_terms = extract_terms(query)
    terms = raw_terms.first(MAX_QUERY_TERMS)
    collected, lexical_capped = append_lexical_candidates(collected, terms)
    Result.new(items: collected, scan_capped: lexical_capped || raw_terms.size > MAX_QUERY_TERMS)
  end

  def exact_sku_scope(query)
    @base_scope.where(normalized_sku: sku_lookup_keys(query)).order(:account_id, :id).limit(@exact_limit)
  end

  def lexical_scope(query)
    terms = extract_terms(query).first(MAX_QUERY_TERMS)
    return @base_scope.order(:account_id, :id).limit(@max_scan + 1) if terms.empty?

    predicate = terms.size > 1 ? match_all_terms(terms) : match_any_term(terms)
    @base_scope.where(predicate).order(:account_id, :id).limit(@max_scan + 1)
  end

  private

  def fetch_unfiltered
    rows = @base_scope.order(:account_id, :id).limit(@max_scan + 1).to_a
    Result.new(items: rows.first(@max_scan), scan_capped: rows.size > @max_scan)
  end

  def fetch_exact_sku(query)
    keys = sku_lookup_keys(query)
    return [] if keys.empty?

    exact_sku_scope(query).to_a
  end

  def sku_lookup_keys(query)
    [Matching.normalize(query), query.to_s.unicode_normalize(:nfkc).downcase.squish].reject(&:blank?).uniq
  end

  def extract_terms(query)
    tokens = Matching.tokens(query)
    return tokens if tokens.any?

    normalized = Matching.normalize(query)
    normalized.present? ? [normalized] : []
  end

  def append_lexical_candidates(collected, terms)
    return [collected, false] if terms.empty?

    scan_capped = false
    collected, scan_capped = append_candidates(collected, match_all_terms(terms)) if terms.size > 1
    return [collected, true] if scan_capped

    append_candidates(collected, match_any_term(terms))
  end

  def append_candidates(collected, predicate)
    remaining = @max_scan - collected.size
    scope = @base_scope.where(predicate)
    scope = scope.where.not(id: collected.map(&:id)) if collected.any?
    return [collected, scope.exists?] if remaining <= 0

    rows = scope.order(:account_id, :id).limit(remaining + 1).to_a
    [collected + rows.first(remaining), rows.size > remaining]
  end

  def match_all_terms(terms)
    terms.map { |term| match_term(term) }.reduce(:and)
  end

  def match_any_term(terms)
    terms.map { |term| match_term(term) }.reduce(:or)
  end

  def match_term(term)
    term_variants(term).map { |needle| match_needle(needle) }.reduce(:or)
  end

  def term_variants(term)
    variants = [term]
    bangla = term.tr(Matching::ASCII_DIGITS, Matching::BANGLA_DIGITS)
    variants << bangla if bangla != term
    variants
  end

  def match_needle(needle)
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(needle)}%"
    predicates = text_column_predicates(pattern) + custom_field_predicates(needle, pattern)
    predicates << variant_exists_predicate(pattern)
    predicates.reduce(:or)
  end

  def text_column_predicates(pattern)
    %i[name sku normalized_sku category description].map do |column|
      @items_table[column].matches(pattern)
    end
  end

  def custom_field_predicates(needle, pattern)
    predicates = Plugent::CatalogueFields::PUBLIC_CUSTOM_FIELDS.map do |key|
      public_custom_field_predicate(key, needle, pattern)
    end
    predicates << jsonb_text_match(@items_table[:custom_fields], 'assistant_aliases', pattern, %w[string])
    predicates
  end

  def public_custom_field_predicate(key, needle, pattern)
    return jsonb_type_check(@items_table[:custom_fields], key, PUBLIC_JSON_TYPES) if key.include?(needle)

    jsonb_text_match(@items_table[:custom_fields], key, pattern, PUBLIC_JSON_TYPES)
  end

  def variant_exists_predicate(pattern)
    option_match = Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.map do |key|
      jsonb_text_match(@variants_table[:options], key, pattern, %w[string])
    end.reduce(:or)

    subquery = @variants_table
               .project(Arel::Nodes.build_quoted(1))
               .where(@variants_table[:account_id].eq(@items_table[:account_id]))
               .where(@variants_table[:catalogue_item_id].eq(@items_table[:id]))
               .where(option_match)
    Arel::Nodes::Exists.new(subquery)
  end

  def jsonb_text_match(column, key, pattern, allowed_types)
    extracted = Arel::Nodes::InfixOperation.new('->>', column, Arel::Nodes.build_quoted(key))
    matched = Arel::Nodes::Matches.new(extracted, Arel::Nodes.build_quoted(pattern), nil, false)
    Arel::Nodes::And.new([jsonb_type_check(column, key, allowed_types), matched])
  end

  def jsonb_type_check(column, key, allowed_types)
    accessed = Arel::Nodes::InfixOperation.new('->', column, Arel::Nodes.build_quoted(key))
    typeof_node = Arel::Nodes::NamedFunction.new('jsonb_typeof', [accessed])
    Arel::Nodes::In.new(typeof_node, allowed_types.map { |type| Arel::Nodes.build_quoted(type) })
  end
end
