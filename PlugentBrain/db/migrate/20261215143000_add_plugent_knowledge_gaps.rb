# frozen_string_literal: true

require_relative '../plugent/knowledge_gaps_schema_v1'

class AddPlugentKnowledgeGaps < ActiveRecord::Migration[7.1]
  def up
    PlugentKnowledgeGapsSchemaV1.install(connection)
  end

  def down
    drop_table 'plugent.knowledge_gaps'
  end
end
