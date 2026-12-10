require_relative '../plugent/catalogue_schema_v1'
require_relative '../plugent/catalogue_details_schema_v1'
require_relative '../plugent/import_retention_v1'

class CompletePlugentCatalogue < ActiveRecord::Migration[8.0]
  def up
    PlugentCatalogueDetailsSchemaV1.install(connection)
    PlugentImportRetentionV1.install(connection)
  end

  def down
    execute 'DROP FUNCTION plugent.trim_expired_imports()'
    execute 'DROP POLICY import_maintenance ON plugent.import_previews'
    execute 'DROP POLICY catalogue_update ON plugent.catalogue_items'
    drop_table 'plugent.catalogue_images'
    drop_table 'plugent.catalogue_variants'
    remove_index 'plugent.catalogue_items', name: 'catalogue_items_parent_key'
    remove_columns 'plugent.catalogue_items', :description, :category
  end
end
