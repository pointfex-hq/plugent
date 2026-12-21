# frozen_string_literal: true

require_relative '../plugent/llm_cache_usage_schema_v1'

class AddPlugentLlmCacheUsage < ActiveRecord::Migration[8.0]
  def up
    PlugentLlmCacheUsageSchemaV1.install(connection)
  end

  def down
    PlugentLlmCacheUsageSchemaV1.uninstall(connection)
  end
end
