# frozen_string_literal: true

# RLS policies and check constraints for durable LLM spend tables.
module PlugentLlmSpendPoliciesV1
  ASSISTANT_ACTIVE = <<~SQL.squish.freeze
    current_setting('plugent.runtime_role', true) = 'assistant'
    AND NULLIF(current_setting('plugent.actor_id', true), '') IS NULL
    AND EXISTS (
      SELECT 1 FROM public.accounts account
      WHERE account.id = %<table_alias>s.account_id
        AND account.status = 0
        AND COALESCE(account.custom_attributes ->> 'marked_for_deletion_at', '') = ''
    )
  SQL

  OWNER_ACTIVE = <<~SQL.squish.freeze
    EXISTS (
      SELECT 1 FROM public.account_users membership
      JOIN public.accounts account ON account.id = membership.account_id
      WHERE membership.account_id = %<table_alias>s.account_id
        AND membership.user_id = NULLIF(current_setting('plugent.actor_id', true), '')::bigint
        AND account.status = 0
        AND membership.role = 1
    )
  SQL

  PLATFORM_POLICY = <<~SQL.squish.freeze
    current_setting('plugent.runtime_role', true) = 'assistant'
    AND NULLIF(current_setting('plugent.actor_id', true), '') IS NULL
    AND NULLIF(current_setting('plugent.account_id', true), '') IS NOT NULL
  SQL

  CONSTRAINTS = [
    ['plugent.llm_attempt_ledgers', 'attempt_no > 0', 'llm_attempt_ledgers_attempt_no_pos'],
    ['plugent.llm_attempt_ledgers', "state IN ('reserved', 'dispatching', 'settled', 'cancelled_before_dispatch', 'unknown')",
     'llm_attempt_ledgers_state_check'],
    ['plugent.llm_attempt_ledgers', 'reserved_micro_bdt >= 0', 'llm_attempt_ledgers_reserved_nonneg'],
    ['plugent.llm_attempt_ledgers', 'settled_micro_bdt IS NULL OR settled_micro_bdt >= 0', 'llm_attempt_ledgers_settled_nonneg'],
    ['plugent.llm_budget_windows', "period_kind IN ('daily', 'monthly')", 'llm_budget_windows_period_kind'],
    ['plugent.llm_budget_windows', 'reserved_micro_bdt >= 0 AND settled_micro_bdt >= 0', 'llm_budget_windows_nonneg'],
    ['plugent.llm_platform_budgets', "period_kind IN ('daily', 'monthly')", 'llm_platform_budgets_period_kind'],
    ['plugent.llm_platform_budgets', 'reserved_micro_bdt >= 0 AND settled_micro_bdt >= 0', 'llm_platform_budgets_nonneg']
  ].freeze

  def self.install(connection)
    install_constraints(connection)
    install_tenant_policies(connection)
    install_platform_policy(connection)
  end

  def self.install_constraints(connection)
    connection.add_foreign_key('plugent.llm_attempt_ledgers', 'public.accounts', name: 'llm_attempt_ledgers_account_fk', on_delete: :cascade)
    connection.add_foreign_key('plugent.llm_budget_windows', 'public.accounts', name: 'llm_budget_windows_account_fk', on_delete: :cascade)
    CONSTRAINTS.each { |table, expr, name| connection.add_check_constraint(table, expr, name: name) }
  end

  def self.install_tenant_policies(connection)
    [%w[plugent.llm_attempt_ledgers llm_attempt_ledgers], %w[plugent.llm_budget_windows llm_budget_windows]].each do |qualified, alias_name|
      enable_rls(connection, qualified)
      expr = tenant_expression(alias_name)
      connection.execute("DROP POLICY IF EXISTS #{alias_name}_tenant_access ON #{qualified}")
      connection.execute("CREATE POLICY #{alias_name}_tenant_access ON #{qualified} FOR ALL USING (#{expr}) WITH CHECK (#{expr})")
    end
  end

  def self.install_platform_policy(connection)
    enable_rls(connection, 'plugent.llm_platform_budgets')
    connection.execute('DROP POLICY IF EXISTS llm_platform_budgets_assistant_access ON plugent.llm_platform_budgets')
    connection.execute(
      'CREATE POLICY llm_platform_budgets_assistant_access ON plugent.llm_platform_budgets ' \
      "FOR ALL USING (#{PLATFORM_POLICY}) WITH CHECK (#{PLATFORM_POLICY})"
    )
  end

  def self.enable_rls(connection, qualified)
    connection.execute("ALTER TABLE #{qualified} ENABLE ROW LEVEL SECURITY")
    connection.execute("ALTER TABLE #{qualified} FORCE ROW LEVEL SECURITY")
  end

  def self.tenant_expression(alias_name)
    account_match = "#{alias_name}.account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint"
    "#{account_match} AND ((#{format(ASSISTANT_ACTIVE, table_alias: alias_name)}) OR (#{format(OWNER_ACTIVE, table_alias: alias_name)}))"
  end

  private_class_method :install_constraints, :install_tenant_policies, :install_platform_policy, :enable_rls, :tenant_expression
end
