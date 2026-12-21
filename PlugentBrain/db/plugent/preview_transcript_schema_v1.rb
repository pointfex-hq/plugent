# frozen_string_literal: true

# Owner-only recording projection. Redis remains the preview acceptance writer.
module PlugentPreviewTranscriptSchemaV1
  module_function

  def install(connection, force: nil)
    connection.create_table('plugent.preview_transcript_turns', force: force) do |table|
      table.bigint :account_id, null: false
      table.bigint :actor_id, null: false
      table.uuid :turn_id, null: false
      table.string :session_key, null: false
      table.bigint :sequence, null: false
      table.text :message, null: false
      table.jsonb :result, null: false, default: {}
      table.integer :policy_revision
      table.timestamps null: false
      table.index %i[account_id actor_id turn_id], unique: true, name: 'idx_plugent_preview_transcript_turn'
      table.index %i[account_id actor_id id], name: 'idx_plugent_preview_transcript_history'
    end
    connection.add_foreign_key('plugent.preview_transcript_turns', 'public.accounts', on_delete: :cascade)
    connection.add_foreign_key('plugent.preview_transcript_turns', 'public.users', column: :actor_id, on_delete: :cascade)
    install_policy(connection)
  end

  def install_policy(connection)
    connection.execute('ALTER TABLE plugent.preview_transcript_turns ENABLE ROW LEVEL SECURITY')
    connection.execute('ALTER TABLE plugent.preview_transcript_turns FORCE ROW LEVEL SECURITY')
    connection.execute(<<~SQL.squish)
      CREATE POLICY owner_preview_access ON plugent.preview_transcript_turns
      USING (#{owner_condition}) WITH CHECK (#{owner_condition})
    SQL
  end

  def owner_condition
    <<~SQL.squish
      account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint
      AND actor_id = NULLIF(current_setting('plugent.actor_id', true), '')::bigint
      AND EXISTS (
        SELECT 1 FROM public.account_users membership
        JOIN public.accounts account ON account.id = membership.account_id
        WHERE membership.account_id = preview_transcript_turns.account_id
          AND membership.user_id = preview_transcript_turns.actor_id
          AND membership.role = 1 AND account.status = 0
          AND COALESCE(account.custom_attributes ->> 'marked_for_deletion_at', '') = ''
      )
    SQL
  end
end
