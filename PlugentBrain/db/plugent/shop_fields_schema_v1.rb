# frozen_string_literal: true

require_relative 'owner_tables_v1'
require_relative 'shop_fields_backfill_v1'

module PlugentShopFieldsSchemaV1
  def self.install(connection, force: nil)
    connection.transaction do
      PlugentShopFieldsBackfillV1.check_visibility!(connection)
      connection.add_column('plugent.catalogue_variants', :published_fields, :jsonb, default: {}, null: false)
      connection.add_index('plugent.catalogue_variants', %i[account_id id], unique: true, name: 'variant_identity_parent')
      connection.create_table('plugent.variant_identities', force: force) do |t|
        t.bigint :account_id, null: false
        t.bigint :variant_id, null: false, index: { unique: true }
        t.jsonb :options, null: false
        t.jsonb :approvals, null: false, default: {}
        t.jsonb :attributes_by_key, null: false, default: {}
      end
      connection.add_foreign_key('plugent.variant_identities', 'plugent.catalogue_variants',
                                 column: %i[account_id variant_id], primary_key: %i[account_id id], on_delete: :cascade)
      PlugentShopFieldsBackfillV1.variants
      PlugentOwnerTablesV1.secure(connection, 'variant_identities')
      item_values(connection, force)
      definitions(connection, force)
    end
  end

  def self.definitions(connection, force)
    connection.create_table('plugent.shop_fields', force: force) do |t|
      t.bigint :account_id, null: false
      t.string :storage_key, null: false, limit: 40
      t.string :publication, null: false, default: 'draft'
      t.integer :revision, null: false, default: 1
      t.integer :value_revision, null: false, default: 1
      t.jsonb :definition, null: false
      t.timestamps
      t.index %i[account_id storage_key], unique: true
    end
    PlugentShopFieldsBackfillV1.seed_definitions
    PlugentOwnerTablesV1.secure(connection, 'shop_fields')
    assistant_policy(connection)
  end

  def self.assistant_policy(connection)
    connection.execute(<<~SQL.squish)
      CREATE POLICY assistant_read ON plugent.shop_fields FOR SELECT USING (
        publication = 'published' AND current_setting('plugent.runtime_role', true) = 'assistant'
        AND NULLIF(current_setting('plugent.actor_id', true), '') IS NULL
        AND account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint
        AND EXISTS (SELECT 1 FROM public.accounts a WHERE a.id = account_id AND a.status = 0
                    AND COALESCE(a.custom_attributes ->> 'marked_for_deletion_at', '') = ''))
    SQL
  end

  def self.item_values(connection, force)
    connection.create_table('plugent.item_field_values', force: force) do |t|
      t.bigint :account_id, null: false
      t.bigint :catalogue_item_id, null: false, index: { unique: true }
      t.jsonb :entries, null: false, default: {}
    end
    connection.add_foreign_key('plugent.item_field_values', 'plugent.catalogue_items',
                               column: %i[account_id catalogue_item_id], primary_key: %i[account_id id], on_delete: :cascade)
    PlugentShopFieldsBackfillV1.item_values
    PlugentOwnerTablesV1.secure(connection, 'item_field_values')
  end
end
