# frozen_string_literal: true

# Prompt-cache accounting (docs/SEARCH-AND-CACHING-PLAN.md A6). Each attempt keeps the cached input tokens its
# provider reported and the cached rate it was priced with. The platform daily window keeps token totals for the
# Platform Admin cache-hit figure. Platform Admin reads only that platform row, never a shop's ledger.
module PlugentLlmCacheUsageSchemaV1
  ATTEMPTS = 'plugent.llm_attempt_ledgers'
  PLATFORM = 'plugent.llm_platform_budgets'
  READ_POLICY = 'llm_platform_budgets_super_admin_read'
  SUPER_ADMIN_READ = <<~SQL.squish.freeze
    current_setting('plugent.runtime_role', true) = 'super_admin'
    AND NULLIF(current_setting('plugent.actor_id', true), '') IS NULL
  SQL
  COLUMNS = [
    [ATTEMPTS, :cached_input_tokens, :integer, {}],
    [ATTEMPTS, :cached_input_rate_usd_per_m, :decimal, { precision: 12, scale: 6 }],
    [PLATFORM, :cache_reported_input_tokens, :bigint, { default: 0, null: false }],
    [PLATFORM, :cached_input_tokens, :bigint, { default: 0, null: false }]
  ].freeze
  CONSTRAINTS = [
    [ATTEMPTS, 'cached_input_tokens IS NULL OR (cached_input_tokens >= 0 AND input_tokens IS NOT NULL ' \
               'AND cached_input_tokens <= input_tokens)', 'llm_attempt_ledgers_cached_tokens'],
    [ATTEMPTS, 'cached_input_rate_usd_per_m IS NULL OR (cached_input_rate_usd_per_m >= 0 ' \
               'AND cached_input_rate_usd_per_m <= input_rate_usd_per_m)', 'llm_attempt_ledgers_cached_rate'],
    [PLATFORM, 'cache_reported_input_tokens >= 0 AND cached_input_tokens >= 0 ' \
               'AND cached_input_tokens <= cache_reported_input_tokens', 'llm_platform_budgets_cache_tokens']
  ].freeze

  def self.install(connection)
    COLUMNS.each do |table, column, type, options|
      connection.add_column(table, column, type, **options) unless connection.column_exists?(table, column)
    end
    CONSTRAINTS.each do |table, expression, name|
      connection.add_check_constraint(table, expression, name: name) unless connection.check_constraint_exists?(table, name: name)
    end
    connection.execute("DROP POLICY IF EXISTS #{READ_POLICY} ON #{PLATFORM}")
    connection.execute("CREATE POLICY #{READ_POLICY} ON #{PLATFORM} FOR SELECT USING (#{SUPER_ADMIN_READ})")
  end

  def self.uninstall(connection)
    connection.execute("DROP POLICY IF EXISTS #{READ_POLICY} ON #{PLATFORM}")
    CONSTRAINTS.each { |table, _expression, name| connection.remove_check_constraint(table, name: name, if_exists: true) }
    COLUMNS.each { |table, column, _type, _options| connection.remove_column(table, column, if_exists: true) }
  end
end
