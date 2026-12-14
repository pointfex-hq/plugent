# frozen_string_literal: true

# PostgreSQL-specific DDL for Super Admin LLM runtime controls and secret-free audit log.
module PlugentLlmControlsSchemaV1
  CONTROLS_TABLE = 'plugent.llm_runtime_controls'
  AUDITS_TABLE = 'plugent.llm_control_audits'

  CONTROL_POLICY = <<~SQL.squish.freeze
    current_setting('plugent.runtime_role', true) IN ('assistant', 'super_admin')
    AND NULLIF(current_setting('plugent.actor_id', true), '') IS NULL
  SQL

  def self.install(connection, force: nil)
    connection.create_schema('plugent') unless connection.schema_exists?('plugent')
    create_controls_table(connection, force)
    create_audits_table(connection, force)
    install_policies(connection)
  end

  def self.uninstall(connection)
    connection.drop_table(AUDITS_TABLE, if_exists: true)
    connection.drop_table(CONTROLS_TABLE, if_exists: true)
  end

  def self.create_controls_table(connection, force)
    connection.create_table(CONTROLS_TABLE, force: force) do |table|
      table.string :singleton_key, limit: 32, default: 'default', null: false
      table.string :active_profile_key, limit: 64
      table.string :active_profile_fingerprint, limit: 64
      table.string :previous_profile_key, limit: 64
      table.string :previous_profile_fingerprint, limit: 64
      table.boolean :paused, default: false, null: false
      table.boolean :draining, default: false, null: false
      table.bigint :generation, default: 1, null: false
      table.integer :lock_version, default: 0, null: false
      table.jsonb :verified_fingerprints, default: {}, null: false
      table.bigint :updated_by_id
      table.timestamps
      table.index :singleton_key, unique: true, name: 'llm_runtime_controls_singleton'
    end
  end

  def self.create_audits_table(connection, force)
    connection.create_table(AUDITS_TABLE, force: force) do |table|
      table.bigint :actor_id, null: false
      table.string :action, limit: 32, null: false
      table.string :from_profile_key, limit: 64
      table.string :to_profile_key, limit: 64
      table.string :profile_fingerprint, limit: 64
      table.bigint :generation, null: false
      table.string :outcome, limit: 32, null: false
      table.string :reason_code, limit: 64
      table.timestamps
      table.index :created_at, name: 'llm_control_audits_created_at'
    end
  end

  def self.install_policies(connection)
    [CONTROLS_TABLE, AUDITS_TABLE].each do |qualified|
      policy_name = "#{qualified.split('.').last}_control_access"
      connection.execute("ALTER TABLE #{qualified} ENABLE ROW LEVEL SECURITY")
      connection.execute("ALTER TABLE #{qualified} FORCE ROW LEVEL SECURITY")
      connection.execute("DROP POLICY IF EXISTS #{policy_name} ON #{qualified}")
      connection.execute("CREATE POLICY #{policy_name} ON #{qualified} FOR ALL USING (#{CONTROL_POLICY}) WITH CHECK (#{CONTROL_POLICY})")
    end
  end

  private_class_method :create_controls_table, :create_audits_table, :install_policies
end
