# frozen_string_literal: true

module PlugentCataloguePhotoSchemaV1
  TABLE = 'plugent.catalogue_images'

  def self.install(connection)
    connection.add_column(TABLE, :photo_embedding, :vector, limit: 512)
    connection.add_column(TABLE, :photo_embedding_version, :string)
    connection.add_column(TABLE, :photo_embedding_digest, :string)
  end
end
