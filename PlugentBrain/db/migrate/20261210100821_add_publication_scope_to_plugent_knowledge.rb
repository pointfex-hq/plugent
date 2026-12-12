# frozen_string_literal: true

require_relative '../plugent/knowledge_publication_schema_v1'

class AddPublicationScopeToPlugentKnowledge < ActiveRecord::Migration[8.0]
  def up
    PlugentKnowledgePublicationSchemaV1.install(connection)
  end

  def down
    remove_columns 'plugent.knowledge_entries', :private_entry, :timed_offer, :expires_at, :category, :catalogue_item_id
  end
end
