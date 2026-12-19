# frozen_string_literal: true

require_relative 'owner_tables_v1'

module PlugentSetupSchemaV1
  def self.install(connection, force: nil)
    create_profiles(connection, force)
    create_settings(connection, force)
    create_knowledge(connection, force)
    %w[setup_profiles business_settings knowledge_entries].each { |table| PlugentOwnerTablesV1.secure(connection, table) }
  end

  def self.create_profiles(connection, force)
    connection.create_table('plugent.setup_profiles', force: force) do |table|
      table.bigint :account_id, null: false, index: { unique: true }
      table.string :template_key, limit: 20, null: false
      table.integer :step, null: false, default: 1
      table.boolean :completed, null: false, default: false
      table.integer :revision, null: false, default: 1
      table.timestamps
    end
  end

  def self.create_settings(connection, force)
    connection.create_table('plugent.business_settings', force: force) do |table|
      table.bigint :account_id, null: false, index: { unique: true }
      table.string :language, limit: 8, null: false, default: 'en'
      table.string :tone, limit: 20, null: false, default: 'friendly'
      table.decimal :delivery_fee_bdt, precision: 12, scale: 2, null: false, default: 0
      table.decimal :delivery_fee_inside_dhaka_bdt, precision: 12, scale: 2
      table.decimal :delivery_fee_outside_dhaka_bdt, precision: 12, scale: 2
      table.text :instructions, null: false, default: ''
      table.integer :revision, null: false, default: 1
      table.timestamps
    end
  end

  def self.create_knowledge(connection, force)
    connection.create_table('plugent.knowledge_entries', force: force) do |table|
      table.bigint :account_id, null: false
      table.string :kind, limit: 20, null: false
      table.string :title, limit: 200, null: false
      table.text :body, null: false
      table.boolean :active, null: false, default: true
      table.integer :revision, null: false, default: 1
      table.timestamps
      table.index %i[account_id id], name: 'knowledge_entries_account_id_id'
    end
  end

  private_class_method :create_profiles, :create_settings, :create_knowledge
end
