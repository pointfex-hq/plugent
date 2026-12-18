# frozen_string_literal: true

module PlugentKnowledgeScopeSchemaV1
  ENTRIES = 'plugent.knowledge_entries'
  SETTINGS = 'plugent.business_settings'
  class Rate < ActiveRecord::Base
    self.table_name = SETTINGS
  end

  def self.install(connection)
    connection.transaction do
      connection.change_table(ENTRIES) do |table|
        table.datetime :starts_at
        table.bigint :variant_id, :topic_id
        table.integer :variant_revision, :topic_revision
        table.string :conditions, :exceptions, limit: 1000
        table.boolean :lost_variant, default: false, null: false
      end
      links(connection)
      configure_rates(connection)
    end
  end

  def self.links(connection)
    connection.add_index('plugent.shop_fields', %i[account_id id], name: 'knowledge_topic_target', unique: true)
    connection.add_foreign_key(ENTRIES, 'plugent.shop_fields', column: %i[account_id topic_id], primary_key: %i[account_id id])
    connection.add_index('plugent.catalogue_variants', %i[account_id catalogue_item_id id], name: 'knowledge_variant_target', unique: true)
    connection.add_foreign_key(
      ENTRIES, 'plugent.catalogue_variants', column: %i[account_id catalogue_item_id variant_id], primary_key: %i[account_id catalogue_item_id id]
    )
    connection.add_foreign_key(ENTRIES, 'plugent.catalogue_items', column: %i[account_id catalogue_item_id], primary_key: %i[account_id id])
    entries = Arel::Table.new(ENTRIES)
    paired = entries[:variant_id].eq(nil).or(entries[:catalogue_item_id].not_eq(nil))
    connection.add_check_constraint(ENTRIES, connection.visitor.compile(paired), name: 'knowledge_variant_requires_item')
    connection.add_index(ENTRIES, %i[account_id variant_id])
    connection.add_index(ENTRIES, %i[account_id topic_id])
  end

  def self.configure_rates(connection)
    connection.change_table(SETTINGS) do |table|
      table.string :delivery_mode, null: false, default: 'unconfigured'
      table.string :fulfillment_method, null: false, default: 'delivery'
      table.string :shop_timezone, null: false, default: 'Asia/Dhaka'
    end
    Rate.reset_column_information
    # Fail visibly on a migration role that would silently skip protected rows.
    raise 'Migration role cannot read forced-RLS settings' if rls_active?(connection)

    complete = Rate.where.not(delivery_fee_inside_dhaka_bdt: nil).where.not(delivery_fee_outside_dhaka_bdt: nil)
    backfill(complete, 'zoned')
    flat = Rate.where(delivery_fee_inside_dhaka_bdt: nil, delivery_fee_outside_dhaka_bdt: nil)
    reviewed = Rate.arel_table[:delivery_fee_bdt].gt(0).or(Rate.arel_table[:flat_fee_confirmed].eq(true))
    backfill(flat.where(reviewed), 'flat')
  end

  def self.backfill(scope, mode)
    scope.find_each do |setting|
      setting.delivery_mode = mode
      setting.save!(touch: false)
    end
  end

  def self.rls_active?(connection)
    function = Arel::Nodes::NamedFunction.new('row_security_active', [Arel::Nodes.build_quoted(SETTINGS)])
    connection.select_value(Arel::SelectManager.new.project(function))
  end
end
