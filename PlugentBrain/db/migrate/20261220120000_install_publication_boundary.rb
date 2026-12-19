# frozen_string_literal: true

require_relative '../plugent/publication_boundary_v1'

class InstallPublicationBoundary < ActiveRecord::Migration[8.0]
  def up
    PlugentPublicationBoundaryV1.install(connection)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Restoring live draft reads would expose unpublished changes'
  end
end
