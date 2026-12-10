# frozen_string_literal: true

require_relative 'owner_tables_v1'

module PlugentImportSchemaV1
  def self.install(connection, force: nil)
    table_name = 'plugent.import_previews'
    connection.create_table(table_name, id: :uuid, default: -> { 'gen_random_uuid()' }, force: force) do |table|
      table.bigint :account_id, null: false
      table.bigint :initiator_id, null: false
      table.string :template_key, limit: 20, null: false
      table.integer :template_version, null: false
      table.string :file_digest, limit: 64, null: false
      table.jsonb :rows, null: false, default: []
      table.jsonb :accepted, null: false, default: []
      table.jsonb :notes, null: false, default: []
      table.datetime :expires_at, null: false
      table.datetime :payload_trimmed_at
      table.datetime :replay_until
      table.jsonb :result
      table.timestamps
      table.index %i[account_id initiator_id expires_at], name: 'import_previews_account_actor_expiry'
    end
    connection.add_foreign_key(table_name, 'public.users', column: :initiator_id, on_delete: :cascade)
    PlugentOwnerTablesV1.secure(connection, 'import_previews', actor_column: 'initiator_id')
  end
end
