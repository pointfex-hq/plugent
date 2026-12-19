require_relative '../plugent/setup_schema_v1'

class CreatePlugentSetup < ActiveRecord::Migration[8.0]
  def up
    PlugentSetupSchemaV1.install(connection)
  end

  def down
    %w[knowledge_entries business_settings setup_profiles].each { |name| drop_table "plugent.#{name}" }
  end
end
