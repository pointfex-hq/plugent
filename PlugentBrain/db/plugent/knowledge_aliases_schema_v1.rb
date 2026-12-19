# frozen_string_literal: true

module PlugentKnowledgeAliasesSchemaV1
  def self.install(connection)
    connection.add_column 'plugent.knowledge_entries', :aliases, :text, array: true, default: [], null: false
  end
end
