# frozen_string_literal: true

require_relative '../plugent/assistant_preferences_schema_v1'

class AddAssistantPreferencesToPlugentBusinessSettings < ActiveRecord::Migration[8.0]
  def up
    PlugentAssistantPreferencesSchemaV1.install(connection)
  end

  def down
    remove_columns 'plugent.business_settings', :assistant_enabled, :model_written_replies, :assistant_channel_overrides
  end
end
