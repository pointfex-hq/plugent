# frozen_string_literal: true

# PostgreSQL policy DDL shared by versioned migrations and fresh schema loads.
module PlugentOwnerTablesV1
  def self.secure(connection, table, actor_column: nil)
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

    connection.add_foreign_key(qualified, 'public.accounts')
    connection.execute("ALTER TABLE #{qualified} ENABLE ROW LEVEL SECURITY")
    connection.execute("ALTER TABLE #{qualified} FORCE ROW LEVEL SECURITY")
    connection.execute("CREATE POLICY owner_access ON #{qualified} USING (#{condition}) WITH CHECK (#{condition})")
  end
end
