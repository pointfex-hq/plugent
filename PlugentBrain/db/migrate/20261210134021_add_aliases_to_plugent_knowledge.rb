# frozen_string_literal: true

require_relative '../plugent/knowledge_aliases_schema_v1'

class AddAliasesToPlugentKnowledge < ActiveRecord::Migration[8.0]
  def up
    PlugentKnowledgeAliasesSchemaV1.install(connection)
  end

  def down
    remove_column 'plugent.knowledge_entries', :aliases
  end
end
