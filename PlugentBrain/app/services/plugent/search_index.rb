# frozen_string_literal: true

# Keeps one shop's meaning-search vectors in step with its published rows (docs/SEARCH-AND-CACHING-PLAN.md B4).
# A vector is kept only while its record is still searchable at the same revision with the same public text.
# Everything else is removed, including vectors of other model versions. Missing vectors are embedded in batches,
# reusing an existing vector when the text is unchanged. When the encoder is down, removals still apply and the
# rest waits for the next run.
class Plugent::SearchIndex
  Record = Data.define(:kind, :id, :revision, :text, :digest) do
    def key = [kind, id, revision, digest]
  end
  Stored = Data.define(:id, :kind, :record_id, :revision, :model, :digest) do
    def key = [kind, record_id, revision, digest]
  end
  Result = Data.define(:embedded, :reused, :removed, :pending)
  MAX_EMBEDDED_PER_RUN = 256
  MODEL = Plugent::Assistant::TextEncoder::VERSION
  STORED_COLUMNS = %i[id record_kind record_id record_revision model_version content_digest].freeze

  # SQL condition: the embeddings row (aliased "embeddings") belongs to this live row's id, revision and model.
  def self.vector_condition(connection, table, kind)
    <<~SQL.squish
      embeddings.account_id = #{table}.account_id AND embeddings.record_kind = #{connection.quote(kind)}
        AND embeddings.record_id = #{table}.id AND embeddings.record_revision = #{table}.revision
        AND embeddings.model_version = #{connection.quote(MODEL)}
    SQL
  end

  # Owner summary: whether meaning search is on and how many searchable published records still lack a
  # vector for their current revision. Call inside Plugent::Facts.published in a context that may read the shop.
  def self.status(account_id)
    return { enabled: false } unless Plugent::Assistant::TextEncoder.configured?

    scopes = { 'knowledge_entry' => Plugent::Facts.source::KnowledgeEntry.eligible_for_assistant(account_id),
               'catalogue_item' => Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id) }
    waiting = scopes.sum do |kind, scope|
      condition = vector_condition(scope.connection, scope.klass.quoted_table_name, kind)
      scope.where("NOT EXISTS (SELECT 1 FROM plugent.search_embeddings embeddings WHERE #{condition})").count
    end
    { enabled: true, waiting_count: waiting }
  end

  def initialize(account_id, encoder: Plugent::Assistant::TextEncoder.new)
    @account_id = account_id
    @context = Context.new(account_id)
    @encoder = encoder
  end

  def run
    records = @context.read { live_records }
    stale_ids, missing = compare(records, stored)
    reused = reusable_vectors(missing)
    fresh = embed(missing.reject { |record| reused.key?(record.digest) })
    vectors = reused.merge(fresh)
    write(stale_ids, missing, vectors)
    Result.new(embedded: fresh.size, reused: missing.count { |record| reused.key?(record.digest) },
               removed: stale_ids.size, pending: missing.count { |record| !vectors.key?(record.digest) })
  end

  private

  def live_records
    knowledge = Plugent::Facts.source::KnowledgeEntry.eligible_for_assistant(@account_id).order(:id).map do |entry|
      record('knowledge_entry', entry, PublicText.knowledge(entry))
    end
    items = Plugent::Facts.source::CatalogueItem.visible_to_assistant(@account_id).order(:id).to_a
    variants = Plugent::Facts.source::CatalogueVariant.where(account_id: @account_id, catalogue_item_id: items.map(&:id))
                                                      .order(:id).group_by(&:catalogue_item_id)
    knowledge + items.map { |item| record('catalogue_item', item, PublicText.item(item, variants.fetch(item.id, []))) }
  end

  def record(kind, row, text)
    Record.new(kind: kind, id: row.id, revision: row.revision, text: text, digest: PublicText.digest(text))
  end

  def stored
    @context.write do
      Plugent::SearchEmbedding.where(account_id: @account_id).pluck(*STORED_COLUMNS).map { |values| Stored.new(*values) }
    end
  end

  # Returns the ids of vectors to remove and the records that need a vector.
  def compare(records, stored_rows)
    wanted = records.reject { |record| record.text.empty? }.index_by(&:key)
    kept = stored_rows.select { |row| row.model == MODEL && wanted.key?(row.key) }
    [(stored_rows - kept).map(&:id), wanted.except(*kept.map(&:key)).values]
  end

  def reusable_vectors(missing)
    return {} if missing.empty?

    @context.write do
      Plugent::SearchEmbedding.where(account_id: @account_id, model_version: MODEL, content_digest: missing.map(&:digest).uniq)
                              .pluck(:content_digest, :embedding).to_h
    end
  end

  # Vectors by digest. Stops quietly at the first encoder failure and keeps what it already has.
  def embed(records)
    vectors = {}
    records.uniq(&:digest).first(MAX_EMBEDDED_PER_RUN).each_slice(Plugent::Assistant::TextEncoder::MAX_TEXTS) do |slice|
      vectors.merge!(slice.map(&:digest).zip(@encoder.passages(slice.map(&:text))).to_h)
    end
    vectors
  rescue Plugent::Assistant::TextEncoder::Unavailable
    vectors
  end

  def write(stale_ids, missing, vectors)
    rows = missing.filter_map do |record|
      vector = vectors[record.digest]
      next unless vector

      { account_id: @account_id, record_kind: record.kind, record_id: record.id, record_revision: record.revision,
        model_version: MODEL, embedding: vector, content_digest: record.digest }
    end
    return if stale_ids.empty? && rows.empty?

    @context.write do
      Plugent::SearchEmbedding.where(account_id: @account_id, id: stale_ids).delete_all if stale_ids.any?
      insert_vectors(rows) if rows.any?
    end
  end

  # The encoder client already checked every vector, and the unique index makes a repeated run a no-op.
  def insert_vectors(rows)
    Plugent::SearchEmbedding.insert_all(rows, unique_by: :index_plugent_search_embeddings_on_record_revision_model) # rubocop:disable Rails/SkipsModelValidations
  end
end
