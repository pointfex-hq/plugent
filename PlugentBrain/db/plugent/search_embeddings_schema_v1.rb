# frozen_string_literal: true

# Meaning-search vectors for published public text (docs/SEARCH-AND-CACHING-PLAN.md B3).
# Vectors are keyed by record, revision and model version and joined to live rows on id and revision, so an
# old vector never matches new text. The table is deliberately outside PlugentPublicationVersionSchemaV1::SOURCES:
# writing a vector must not bump the shop version or invalidate answers.
module PlugentSearchEmbeddingsSchemaV1
  TABLE = 'plugent.search_embeddings'
  DIMENSIONS = 384
  RECORD_KINDS = %w[knowledge_entry catalogue_item].freeze
  TENANT = "account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint"
  ACTOR = "NULLIF(current_setting('plugent.actor_id', true), '')::bigint"
  ACTIVE_ACCOUNT = <<~SQL.squish.freeze
    EXISTS (SELECT 1 FROM public.accounts a WHERE a.id = search_embeddings.account_id AND a.status = 0
            AND COALESCE(a.custom_attributes ->> 'marked_for_deletion_at', '') = '')
  SQL
  # Same owner rule as PlugentOwnerTablesV1.secure, which only accepts its own table list.
  OWNER = <<~SQL.squish.freeze
    #{TENANT} AND EXISTS (
      SELECT 1 FROM public.account_users membership
      JOIN public.accounts account ON account.id = membership.account_id
      WHERE membership.account_id = search_embeddings.account_id
        AND membership.user_id = #{ACTOR} AND membership.role = 1 AND account.status = 0)
  SQL

  def self.install(connection, force: nil)
    # rubocop:disable Rails/CreateTableWithTimestamps -- create_table below adds t.timestamps.
    create_table(connection, force)
    # rubocop:enable Rails/CreateTableWithTimestamps
    secure(connection)
  end

  def self.create_table(connection, force)
    connection.create_table(TABLE, force: force) do |t|
      t.bigint :account_id, null: false
      t.string :record_kind, null: false, limit: 32
      t.bigint :record_id, null: false
      t.integer :record_revision, null: false
      t.string :model_version, null: false, limit: 80
      t.vector :embedding, limit: DIMENSIONS, null: false
      t.string :content_digest, null: false, limit: 64
      t.timestamps null: false
    end
    connection.add_index TABLE, %i[account_id record_kind record_id record_revision model_version],
                         unique: true, name: 'index_plugent_search_embeddings_on_record_revision_model'
    connection.add_check_constraint TABLE, "record_kind IN (#{RECORD_KINDS.map { |kind| connection.quote(kind) }.join(', ')})",
                                    name: 'search_embeddings_record_kind'
    connection.add_check_constraint TABLE, "content_digest ~ '^[0-9a-f]{64}$'", name: 'search_embeddings_content_digest'
    connection.add_foreign_key TABLE, 'public.accounts', on_delete: :cascade
  end

  def self.secure(connection)
    connection.execute("ALTER TABLE #{TABLE} ENABLE ROW LEVEL SECURITY")
    connection.execute("ALTER TABLE #{TABLE} FORCE ROW LEVEL SECURITY")
    connection.execute("CREATE POLICY owner_access ON #{TABLE} USING (#{OWNER}) WITH CHECK (#{OWNER})")
    connection.execute("CREATE POLICY assistant_read ON #{TABLE} FOR SELECT USING (#{service_condition('assistant')})")
    # Indexing jobs and the reconcile cron write vectors for one shop without acting as its owner.
    condition = service_condition('indexer')
    connection.execute("CREATE POLICY indexer_write ON #{TABLE} USING (#{condition}) WITH CHECK (#{condition})")
  end

  def self.service_condition(role)
    "current_setting('plugent.runtime_role', true) = '#{role}' AND #{ACTOR} IS NULL AND #{TENANT} AND #{ACTIVE_ACCOUNT}"
  end

  def self.uninstall(connection)
    connection.drop_table(TABLE, if_exists: true)
  end
end
