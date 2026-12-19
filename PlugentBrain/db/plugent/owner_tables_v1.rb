# frozen_string_literal: true

# PostgreSQL policy DDL shared by versioned migrations and fresh schema loads.
module PlugentOwnerTablesV1
  OWNER_TABLES = %w[setup_profiles business_settings knowledge_entries knowledge_gaps variant_identities shop_fields item_field_values
                    publication_versions].freeze

  def self.secure(connection, table, actor_column: nil, on_delete: nil)
    valid = actor_column.nil? && OWNER_TABLES.include?(table)
    raise ArgumentError unless valid || (table == 'import_previews' && actor_column == 'initiator_id')

    qualified = "plugent.#{table}"
    tenant = "account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint"
    actor = "NULLIF(current_setting('plugent.actor_id', true), '')::bigint"
    actor_scope = "#{actor_column} = #{actor} AND " if actor_column
    condition = <<~SQL.squish
      #{tenant} AND #{actor_scope}EXISTS (
        SELECT 1 FROM public.account_users membership
        JOIN public.accounts account ON account.id = membership.account_id
        WHERE membership.account_id = #{table}.account_id
          AND membership.user_id = #{actor}
          AND membership.role = 1
          AND account.status = 0
      )
    SQL

    connection.add_foreign_key(qualified, 'public.accounts', on_delete: on_delete)
    connection.execute("ALTER TABLE #{qualified} ENABLE ROW LEVEL SECURITY")
    connection.execute("ALTER TABLE #{qualified} FORCE ROW LEVEL SECURITY")
    connection.execute("CREATE POLICY owner_access ON #{qualified} USING (#{condition}) WITH CHECK (#{condition})")
  end
end
