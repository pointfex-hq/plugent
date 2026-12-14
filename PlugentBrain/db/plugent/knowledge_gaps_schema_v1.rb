# frozen_string_literal: true

require_relative 'owner_tables_v1'

module PlugentKnowledgeGapsSchemaV1
  TOPICS = %w[warranty allergens delivery_eta return_policy].freeze

  module_function

  def install(connection, force: nil)
    connection.create_table('plugent.knowledge_gaps', force: force) do |table|
      table.bigint :account_id, null: false
      table.string :topic, null: false
      table.datetime :dismissed_at
      table.timestamps
      table.index %i[account_id topic], unique: true, name: 'idx_plugent_knowledge_gaps_topic'
      table.check_constraint "topic IN (#{TOPICS.map { |topic| connection.quote(topic) }.join(', ')})", name: 'knowledge_gaps_known_topic'
    end
    PlugentOwnerTablesV1.secure(connection, 'knowledge_gaps')
    connection.remove_foreign_key('plugent.knowledge_gaps', column: :account_id)
    connection.add_foreign_key('plugent.knowledge_gaps', 'public.accounts', on_delete: :cascade)
  end
end
