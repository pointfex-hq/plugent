# frozen_string_literal: true

module PlugentAssistantPreferencesSchemaV1
  def self.install(connection)
    connection.change_table('plugent.business_settings', bulk: true) do |table|
      table.boolean :assistant_enabled, default: true, null: false
      table.boolean :model_written_replies, default: false, null: false
      table.jsonb :assistant_channel_overrides, default: {}, null: false
    end
  end
end
