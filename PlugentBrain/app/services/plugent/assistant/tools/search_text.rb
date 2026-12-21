# frozen_string_literal: true

module Plugent::Assistant::Tools::SearchText
  # How a returned row was found, strongest first. Counts go to the Owner trace only, never to the model.
  MATCH_KINDS = %i[exact keyword spelling meaning].freeze

  def self.match_counts(kinds)
    MATCH_KINDS.index_with { |kind| kinds.count(kind) }
  end

  # Normalize stored text before filtering so mixed digit scripts survive the candidate cap.
  def self.normalized(expression)
    matching = Plugent::Assistant::Tools::TextMatching
    nfkc = Arel::Nodes::NamedFunction.new('pg_catalog.normalize', [expression, Arel::Nodes.build_quoted('NFKC')])
    digits = [matching::BANGLA_DIGITS, matching::ASCII_DIGITS].map { |value| Arel::Nodes.build_quoted(value) }
    Arel::Nodes::NamedFunction.new('translate', [nfkc, *digits])
  end

  # Spelling match (pg_trgm): the best strict word similarity between any buyer term and whole words
  # of the text. pg_trgm folds case, and under a UTF-8 ctype it reads Bangla letters and vowel signs.
  def self.similarity(terms, expression)
    scores = terms.map do |term|
      Arel::Nodes::NamedFunction.new('strict_word_similarity', [Arel::Nodes.build_quoted(term), expression])
    end
    scores.one? ? scores.first : Arel::Nodes::NamedFunction.new('GREATEST', scores)
  end

  # Spelling match is for words only. Numbers, sizes and codes must match exactly, and terms shorter than
  # three letters share too many trigrams with unrelated words. A term that some keyword candidate already
  # matched is not spelled again, so only the buyer's unmatched words reach the spelling pass.
  def self.similarity_terms(scope, terms, collected, &)
    matching = Plugent::Assistant::Tools::TextMatching
    words = terms.select { |term| term.length >= matching::SIMILARITY_MIN_LENGTH && term.match?(/\A[\p{L}\p{M}]+\z/) }
    words = unmatched_terms(scope, words, collected, &) if words.any? && collected.any?
    words.first(matching::SIMILARITY_MAX_TERMS)
  end

  # One aggregate over the collected rows says which terms matched at least one of them.
  def self.unmatched_terms(scope, terms, collected)
    flags = terms.map { |term| Arel::Nodes::NamedFunction.new('bool_or', [yield(term)]) }
    matched = Array(scope.where(id: collected.map(&:id)).pick(*flags))
    terms.reject.with_index { |_term, index| matched[index] }
  end

  # Runs one spelling pass after the keyword passes. Candidates come from the same scoped relation and the
  # remaining scan budget, most similar first. Returns [rows, capped, similarity by id].
  def self.similar_candidates(scope, table, similarity, collected:, max_scan:)
    threshold = Plugent::Assistant::Tools::TextMatching::SIMILARITY_THRESHOLD
    scope = scope.where(similarity.gteq(threshold))
    scope = scope.where.not(id: collected.map(&:id)) if collected.any?
    remaining = max_scan - collected.size
    return [collected, scope.exists?, {}] if remaining <= 0

    rows = most_similar(scope, table, similarity, remaining + 1)
    kept = rows.first(remaining)
    [collected + kept, rows.size > remaining, kept.to_h { |row| [row.id, row.read_attribute('search_similarity').to_f] }]
  end

  def self.most_similar(scope, table, similarity, limit)
    # Arel's Function#as would rename the shared node in WHERE and ORDER BY too.
    selected = Arel::Nodes::As.new(similarity, Arel.sql('search_similarity'))
    scope.select(table[Arel.star], selected).order(similarity.desc, :account_id, :id).limit(limit).to_a
  end
end
