# frozen_string_literal: true

module PlugentPublicationBoundaryV1
  FILTERS = {
    catalogue_items: "status = 'visible'",
    catalogue_variants: 'catalogue_item_id IN (SELECT id FROM plugent.live_catalogue_items WHERE account_id = tenant)',
    shop_fields: "publication = 'published'",
    knowledge_entries: 'active AND NOT private_entry AND NOT lost_variant AND
      (catalogue_item_id IS NULL OR catalogue_item_id IN (SELECT id FROM plugent.live_catalogue_items WHERE account_id = tenant))',
    business_settings: 'true'
  }.freeze

  def self.install(db)
    db.execute(<<~SQL)
      ALTER TABLE plugent.publication_versions ADD COLUMN published_version bigint NOT NULL DEFAULT 0;
      CREATE TABLE plugent.publication_requests (
        account_id bigint PRIMARY KEY REFERENCES public.accounts ON DELETE CASCADE,
        actor_id bigint NOT NULL, expected bigint NOT NULL, requested_at timestamptz DEFAULT now() NOT NULL
      );
      ALTER TABLE plugent.publication_requests ENABLE ROW LEVEL SECURITY;
      CREATE POLICY submit ON plugent.publication_requests FOR INSERT WITH CHECK (
        account_id = nullif(current_setting('plugent.account_id', true),'')::bigint
        AND actor_id = nullif(current_setting('plugent.actor_id', true),'')::bigint
        AND EXISTS (SELECT FROM public.account_users m WHERE m.account_id = publication_requests.account_id
                    AND m.user_id = actor_id AND m.role = 1));
    SQL
    FILTERS.each_key do |name|
      db.execute(<<~SQL)
        CREATE TABLE plugent.live_#{name} (LIKE plugent.#{name} INCLUDING CONSTRAINTS, PRIMARY KEY (id),
          FOREIGN KEY (account_id) REFERENCES public.accounts ON DELETE CASCADE);
        CREATE INDEX ON plugent.live_#{name} (account_id);
        ALTER TABLE plugent.live_#{name} ENABLE ROW LEVEL SECURITY;
        CREATE POLICY read_snapshot ON plugent.live_#{name} FOR SELECT USING (
          account_id = nullif(current_setting('plugent.account_id', true),'')::bigint
          AND EXISTS (SELECT FROM public.accounts a WHERE a.id = account_id AND a.status = 0
            AND coalesce(a.custom_attributes->>'marked_for_deletion_at','') = '')
          AND ((current_setting('plugent.runtime_role', true) = 'assistant'
                AND nullif(current_setting('plugent.actor_id', true),'') IS NULL)
            OR EXISTS (SELECT FROM public.account_users m WHERE m.account_id = live_#{name}.account_id
              AND m.role = 1 AND m.user_id = nullif(current_setting('plugent.actor_id', true),'')::bigint)));
        CREATE POLICY draft_only ON plugent.#{name} AS RESTRICTIVE FOR SELECT USING (
          current_setting('plugent.runtime_role', true) IS DISTINCT FROM 'assistant');
      SQL
    end
    db.execute(<<~SQL)
      CREATE POLICY scheduled ON plugent.live_knowledge_entries AS RESTRICTIVE FOR SELECT USING (
        (starts_at IS NULL OR starts_at <= CURRENT_TIMESTAMP) AND (expires_at IS NULL OR expires_at > CURRENT_TIMESTAMP));
      INSERT INTO plugent.publication_versions(account_id, version, created_at, updated_at)
      SELECT DISTINCT account_id, 1, now(), now() FROM (
        #{FILTERS.keys.map { |name| "SELECT account_id FROM plugent.#{name}" }.join(' UNION ALL ')}
      ) existing ON CONFLICT (account_id) DO NOTHING;
    SQL
    db.execute(File.read(File.join(__dir__, 'publication_boundary_v1.sql')).sub('-- COPY_REVIEWED', copy_sql(db)))
  end

  def self.copy_sql(db)
    FILTERS.map do |table, condition|
      columns = db.columns("plugent.live_#{table}").map { |column| db.quote_column_name(column.name) }.join(', ')
      "DELETE FROM plugent.live_#{table} WHERE account_id = tenant;
       INSERT INTO plugent.live_#{table} (#{columns}) SELECT #{columns} FROM plugent.#{table} WHERE account_id = tenant AND (#{condition});"
    end.join("\n")
  end
end
