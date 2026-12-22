# frozen_string_literal: true

require_relative '../plugent/search_embeddings_schema_v1'

class AddPlugentSearchEmbeddings < ActiveRecord::Migration[8.0]
  def up
    PlugentSearchEmbeddingsSchemaV1.install(connection)
  end

  def down
    PlugentSearchEmbeddingsSchemaV1.uninstall(connection)
  end
end
