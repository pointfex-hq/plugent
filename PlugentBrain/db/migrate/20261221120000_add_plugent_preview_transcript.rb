# frozen_string_literal: true

require_relative '../plugent/preview_transcript_schema_v1'

class AddPlugentPreviewTranscript < ActiveRecord::Migration[7.1]
  def up
    PlugentPreviewTranscriptSchemaV1.install(connection)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Retain recorded Owner preview turns during rollback'
  end
end
