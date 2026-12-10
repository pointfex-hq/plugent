require_relative '../plugent/import_schema_v1'

class CreatePlugentImports < ActiveRecord::Migration[8.0]
  def up
    PlugentImportSchemaV1.install(connection)
  end

  def down
    drop_table 'plugent.import_previews'
  end
end
