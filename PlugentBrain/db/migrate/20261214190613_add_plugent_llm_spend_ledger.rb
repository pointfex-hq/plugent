# frozen_string_literal: true

require_relative '../plugent/llm_spend_schema_v1'

class AddPlugentLlmSpendLedger < ActiveRecord::Migration[7.1]
  def up
    PlugentLlmSpendSchemaV1.install(connection)
  end

  def down
    PlugentLlmSpendSchemaV1.uninstall(connection)
  end
end
