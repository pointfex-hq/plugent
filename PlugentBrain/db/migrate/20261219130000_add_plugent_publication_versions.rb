# frozen_string_literal: true

require_relative '../plugent/publication_version_schema_v1'

class AddPlugentPublicationVersions < ActiveRecord::Migration[8.0]
  def up
    PlugentPublicationVersionSchemaV1.install(connection)
  end

  def down
    PlugentPublicationVersionSchemaV1.uninstall(connection)
  end
end
