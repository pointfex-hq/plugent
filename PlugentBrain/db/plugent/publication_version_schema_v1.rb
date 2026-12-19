# frozen_string_literal: true

require_relative 'owner_tables_v1'

module PlugentPublicationVersionSchemaV1
  SOURCES = %w[catalogue_items catalogue_variants knowledge_entries business_settings shop_fields item_field_values variant_identities].freeze
  TRIGGER_FUNCTION = <<~SQL.squish.freeze
    CREATE FUNCTION plugent.bump_publication_version() RETURNS trigger
    LANGUAGE plpgsql AS $$
    DECLARE target_account_id bigint;
    BEGIN
      target_account_id := COALESCE(NEW.account_id, OLD.account_id);
      INSERT INTO plugent.publication_versions (account_id, version, created_at, updated_at)
      VALUES (target_account_id, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
      ON CONFLICT (account_id) DO UPDATE
        SET version = plugent.publication_versions.version + 1, updated_at = CURRENT_TIMESTAMP;
      RETURN COALESCE(NEW, OLD);
    END;
    $$
  SQL

  def self.install(connection, force: nil)
    # rubocop:disable Rails/CreateTableWithTimestamps -- table is created in the schema helper.
    create_table(connection, force)
    # rubocop:enable Rails/CreateTableWithTimestamps
    install_policy(connection)
    install_trigger(connection)
  end

  def self.create_table(connection, force)
    connection.create_table('plugent.publication_versions', force: force, id: false) do |t|
      t.bigint :account_id, null: false, primary_key: true
      t.bigint :version, null: false, default: 0
      t.timestamps null: false
    end
    PlugentOwnerTablesV1.secure(connection, 'publication_versions', on_delete: :cascade)
  end

  def self.install_policy(connection)
    connection.execute(<<~SQL.squish)
      CREATE POLICY assistant_read ON plugent.publication_versions FOR SELECT USING (
        current_setting('plugent.runtime_role', true) = 'assistant'
        AND NULLIF(current_setting('plugent.actor_id', true), '') IS NULL
        AND account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint
        AND EXISTS (SELECT 1 FROM public.accounts a WHERE a.id = account_id AND a.status = 0
                    AND COALESCE(a.custom_attributes ->> 'marked_for_deletion_at', '') = ''))
    SQL
  end

  def self.install_trigger(connection)
    connection.execute(TRIGGER_FUNCTION)
    SOURCES.each do |table|
      connection.execute(<<~SQL.squish)
        CREATE TRIGGER publication_version_changed AFTER INSERT OR UPDATE OR DELETE ON plugent.#{table}
        FOR EACH ROW EXECUTE FUNCTION plugent.bump_publication_version()
      SQL
    end
  end

  def self.uninstall(connection)
    SOURCES.each { |table| connection.execute("DROP TRIGGER IF EXISTS publication_version_changed ON plugent.#{table}") }
    connection.execute('DROP FUNCTION IF EXISTS plugent.bump_publication_version()')
    connection.execute('DROP POLICY IF EXISTS assistant_read ON plugent.publication_versions')
    connection.execute('DROP POLICY IF EXISTS owner_access ON plugent.publication_versions')
    connection.drop_table('plugent.publication_versions', if_exists: true)
  end
end
