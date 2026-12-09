class AddPlugentCataloguePhotoEmbeddings < ActiveRecord::Migration[8.0]
  def change
    add_column 'plugent.catalogue_images', :photo_embedding, :vector, limit: 512
    add_column 'plugent.catalogue_images', :photo_embedding_version, :string
    add_column 'plugent.catalogue_images', :photo_embedding_digest, :string
  end
end
