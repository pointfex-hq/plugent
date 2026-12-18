# frozen_string_literal: true

require_relative '../plugent/knowledge_scope_schema_v1'

class InstallPlugentScopedKnowledge < ActiveRecord::Migration[8.0]
  def up
    PlugentKnowledgeScopeSchemaV1.install(connection)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Preserve reviewed rates and scoped answers'
  end
end
