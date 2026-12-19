# frozen_string_literal: true

require_relative '../plugent/owner_catalogue_v1'

class RestrictPlugentCatalogueToOwners < ActiveRecord::Migration[8.0]
  def up
    PlugentOwnerCatalogueV1.install(connection)
  end

  def down
    PlugentOwnerCatalogueV1.uninstall(connection)
  end
end
