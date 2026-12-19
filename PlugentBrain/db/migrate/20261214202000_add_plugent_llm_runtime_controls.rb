# frozen_string_literal: true

require_relative '../plugent/llm_controls_schema_v1'

class AddPlugentLlmRuntimeControls < ActiveRecord::Migration[7.1]
  def up
    PlugentLlmControlsSchemaV1.install(connection)
  end

  def down
    PlugentLlmControlsSchemaV1.uninstall(connection)
  end
end
