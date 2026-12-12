# frozen_string_literal: true

require_relative '../plugent/assistant_runtime_schema_v1'

class AddPlugentAssistantRuntimeRls < ActiveRecord::Migration[8.0]
  def up
    PlugentAssistantRuntimeSchemaV1.install(connection)
  end

  def down
    PlugentAssistantRuntimeSchemaV1.uninstall(connection)
  end
end
