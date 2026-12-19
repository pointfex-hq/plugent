require_relative '../plugent/catalogue_photo_schema_v1'

class AddPlugentCataloguePhotoEmbeddings < ActiveRecord::Migration[8.0]
  def up
    PlugentCataloguePhotoSchemaV1.install(connection)
  end

  def down
    remove_columns PlugentCataloguePhotoSchemaV1::TABLE, :photo_embedding, :photo_embedding_version, :photo_embedding_digest
  end
end
