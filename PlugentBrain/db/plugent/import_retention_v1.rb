# frozen_string_literal: true

module PlugentImportRetentionV1
  def self.install(connection)
    connection.execute('CREATE POLICY import_maintenance ON plugent.import_previews TO CURRENT_USER USING (true) WITH CHECK (true)')
    connection.execute(trim_function_sql)
    connection.execute('REVOKE ALL ON FUNCTION plugent.trim_expired_imports() FROM PUBLIC')
  end

  def self.trim_function_sql # rubocop:disable Metrics/MethodLength
    <<~SQL.squish
      CREATE OR REPLACE FUNCTION plugent.trim_expired_imports() RETURNS void
      LANGUAGE sql SECURITY DEFINER SET search_path = pg_catalog, pg_temp
      AS $$
        WITH expired AS (
          SELECT id FROM plugent.import_previews
          WHERE result IS NULL AND expires_at <= CURRENT_TIMESTAMP AND payload_trimmed_at IS NULL
          ORDER BY expires_at LIMIT 100 FOR UPDATE SKIP LOCKED
        )
        UPDATE plugent.import_previews AS preview
        SET rows = '[]'::jsonb, accepted = '[]'::jsonb, notes = '[]'::jsonb,
            payload_trimmed_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP
        FROM expired WHERE preview.id = expired.id;

        WITH stale AS (
          SELECT id FROM plugent.import_previews
          WHERE coalesce(replay_until, expires_at) < CURRENT_TIMESTAMP - INTERVAL '30 days'
          ORDER BY coalesce(replay_until, expires_at) LIMIT 100 FOR UPDATE SKIP LOCKED
        )
        DELETE FROM plugent.import_previews preview USING stale WHERE preview.id = stale.id;
      $$;
    SQL
  end
end
