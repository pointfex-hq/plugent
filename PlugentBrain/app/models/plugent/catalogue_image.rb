# frozen_string_literal: true

class Plugent::CatalogueImage < ApplicationRecord
  self.table_name = 'plugent.catalogue_images'

  has_neighbors :photo_embedding, dimensions: 512

  belongs_to :account
  belongs_to :catalogue_item, class_name: 'Plugent::CatalogueItem'
end
