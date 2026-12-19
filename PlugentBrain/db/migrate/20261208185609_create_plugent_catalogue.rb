require_relative '../plugent/catalogue_schema_v1'

class CreatePlugentCatalogue < ActiveRecord::Migration[8.0]
  def up
    add_column :accounts, :plugent_catalogue_started, :boolean, default: false, null: false
    PlugentCatalogueSchemaV1.install(connection)
  end

  def down
    drop_table 'plugent.catalogue_items'
    drop_schema 'plugent'
    remove_column :accounts, :plugent_catalogue_started
  end
end
