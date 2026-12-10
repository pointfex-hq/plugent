# frozen_string_literal: true

module PlugentKnowledgePublicationSchemaV1
  def self.install(connection)
    connection.change_table('plugent.knowledge_entries', bulk: true) do |table|
      table.boolean :private_entry, default: false, null: false
      table.boolean :timed_offer, default: false, null: false
      table.datetime :expires_at
      table.string :category, limit: 100
      table.bigint :catalogue_item_id
    end
    connection.add_index('plugent.knowledge_entries', %i[account_id catalogue_item_id], name: 'knowledge_entries_account_product')
  end
end
