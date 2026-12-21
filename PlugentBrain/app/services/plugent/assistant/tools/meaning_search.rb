# frozen_string_literal: true

# Meaning match for the search tools (docs/SEARCH-AND-CACHING-PLAN.md B5/B6). The buyer query is embedded
# before the read transaction opens, within the turn's remaining time. Candidates come only from rows the
# tool's own scope already allows, with a vector for the same record, revision, model and public text.
# Results stay candidates: the tools return them with current references like any other match.
module Plugent::Assistant::Tools::MeaningSearch
  Encoder = Plugent::Assistant::TextEncoder
  PublicText = Plugent::SearchIndex::PublicText
  Candidate = Data.define(:row, :similarity)
  LIMIT = 10
  # Leaves the turn time to read, answer and retry after the query is embedded.
  TURN_RESERVE = 3.0
  MIN_TIMEOUT = 0.25

  module_function

  # Nil means keyword and spelling search only: the encoder is off, down or slow, or the turn is nearly over.
  def query_vector(text, time_budget:, encoder: Encoder.new)
    return if text.blank? || !Encoder.configured?

    timeout = Encoder::QUERY_TIMEOUT
    timeout = [timeout, time_budget - TURN_RESERVE].min if time_budget
    return if timeout < MIN_TIMEOUT

    encoder.query(text, timeout: timeout)
  rescue Encoder::Unavailable
    nil
  end

  # Nearest rows of scope above floor, nearest first. Call inside the tool's read transaction.
  def candidates(scope, kind:, vector:, floor:)
    connection = scope.connection
    table = scope.klass.quoted_table_name
    distance = "embeddings.embedding <=> #{connection.quote(literal(vector))}::vector"
    rows = scope.joins(join_sql(connection, table, kind))
                .where("#{distance} <= ?", 1 - floor)
                .select("#{table}.*", 'embeddings.content_digest AS meaning_digest', "1 - (#{distance}) AS meaning_similarity")
                .reorder(Arel.sql("#{distance}, #{table}.id")).limit(LIMIT).to_a
    rows.map { |row| Candidate.new(row: row, similarity: row.meaning_similarity.to_f) }
  end

  # Drops a vector whose text no longer matches the live row, such as after a trigger withdrew a field.
  def current(candidates)
    candidates.select { |candidate| PublicText.digest(yield(candidate.row)) == candidate.row.meaning_digest }
  end

  def join_sql(connection, table, kind)
    <<~SQL.squish
      JOIN plugent.search_embeddings embeddings ON embeddings.account_id = #{table}.account_id
        AND embeddings.record_kind = #{connection.quote(kind)} AND embeddings.record_id = #{table}.id
        AND embeddings.record_revision = #{table}.revision AND embeddings.model_version = #{connection.quote(Encoder::VERSION)}
    SQL
  end

  def literal(vector)
    "[#{vector.map { |value| Float(value) }.join(',')}]"
  end
end
