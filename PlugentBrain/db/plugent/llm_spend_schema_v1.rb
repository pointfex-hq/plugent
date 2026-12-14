# frozen_string_literal: true

require_relative 'llm_spend_policies_v1'

# PostgreSQL-specific DDL for durable LLM spend accounting and RLS isolation.
# Shared by versioned migrations and fresh schema loads.
module PlugentLlmSpendSchemaV1
  ATTEMPTS_TABLE = 'plugent.llm_attempt_ledgers'
  SHOP_BUDGETS_TABLE = 'plugent.llm_budget_windows'
  PLATFORM_BUDGETS_TABLE = 'plugent.llm_platform_budgets'

  def self.install(connection, force: nil)
    connection.create_schema('plugent') unless connection.schema_exists?('plugent')
    create_attempts_table(connection, force)
    create_shop_budgets_table(connection, force)
    create_platform_budgets_table(connection, force)
    PlugentLlmSpendPoliciesV1.install(connection)
  end

  def self.uninstall(connection)
    connection.drop_table(ATTEMPTS_TABLE, if_exists: true)
    connection.drop_table(SHOP_BUDGETS_TABLE, if_exists: true)
    connection.drop_table(PLATFORM_BUDGETS_TABLE, if_exists: true)
  end

  def self.create_attempts_table(connection, force)
    connection.create_table(ATTEMPTS_TABLE, force: force) do |table|
      define_attempt_identity(table)
      define_attempt_accounting(table)
      define_attempt_telemetry(table)
      table.timestamps
      table.index %i[account_id turn_id attempt_no], unique: true, name: 'llm_attempt_ledgers_unique_attempt'
      table.index %i[account_id period_date], name: 'llm_attempt_ledgers_account_date'
      table.index %i[state updated_at], name: 'llm_attempt_ledgers_state_updated'
    end
  end

  def self.define_attempt_identity(table)
    table.bigint :account_id, null: false
    table.string :turn_id, limit: 64, null: false
    table.integer :attempt_no, null: false
    table.string :profile_key, limit: 64, null: false
    table.string :profile_fingerprint, limit: 64, null: false
    table.string :provider, limit: 32, null: false
    table.string :model, limit: 120, null: false
    table.string :state, limit: 32, default: 'reserved', null: false
    table.date :period_date, null: false
    table.string :period_month, limit: 7, null: false
  end

  def self.define_attempt_accounting(table)
    table.bigint :reserved_micro_bdt, default: 0, null: false
    table.bigint :settled_micro_bdt
    table.decimal :usd_to_bdt_rate, precision: 10, scale: 4, null: false
    table.string :conversion_rule, limit: 64, default: 'ceil_usd_x_rate_micro_bdt', null: false
    table.decimal :input_rate_usd_per_m, precision: 12, scale: 6, null: false
    table.decimal :output_rate_usd_per_m, precision: 12, scale: 6, null: false
    table.integer :input_tokens
    table.integer :output_tokens
    table.integer :thinking_tokens
  end

  def self.define_attempt_telemetry(table)
    table.integer :wire_bytes
    table.integer :http_status
    table.string :failure_class, limit: 32
    table.string :provider_error_code, limit: 64
    table.string :claim_token, limit: 64
    table.datetime :dispatched_at
    table.datetime :settled_at
  end

  def self.create_shop_budgets_table(connection, force)
    connection.create_table(SHOP_BUDGETS_TABLE, force: force) do |table|
      table.bigint :account_id, null: false
      table.string :period_kind, limit: 10, null: false
      table.string :period_key, limit: 10, null: false
      table.bigint :reserved_micro_bdt, default: 0, null: false
      table.bigint :settled_micro_bdt, default: 0, null: false
      table.bigint :migrated_redis_micro_bdt, default: 0, null: false
      table.timestamps
      table.index %i[account_id period_kind period_key], unique: true, name: 'llm_budget_windows_unique'
    end
  end

  def self.create_platform_budgets_table(connection, force)
    connection.create_table(PLATFORM_BUDGETS_TABLE, force: force) do |table|
      table.string :period_kind, limit: 10, null: false
      table.string :period_key, limit: 10, null: false
      table.bigint :reserved_micro_bdt, default: 0, null: false
      table.bigint :settled_micro_bdt, default: 0, null: false
      table.timestamps
      table.index %i[period_kind period_key], unique: true, name: 'llm_platform_budgets_unique'
    end
  end

  private_class_method :create_attempts_table, :define_attempt_identity, :define_attempt_accounting,
                       :define_attempt_telemetry, :create_shop_budgets_table, :create_platform_budgets_table
end
