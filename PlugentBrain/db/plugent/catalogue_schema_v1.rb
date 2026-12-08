# frozen_string_literal: true

# PostgreSQL-specific DDL. Rails' Ruby schema dumper cannot reload RLS policies.
module PlugentCatalogueSchemaV1
  TABLE = 'plugent.catalogue_items'
  MEMBER = <<~SQL.squish.freeze
    catalogue_items.account_id = NULLIF(current_setting('plugent.account_id', true), '')::bigint
    AND EXISTS (
      SELECT 1 FROM public.account_users membership
      JOIN public.accounts account ON account.id = membership.account_id
      WHERE membership.account_id = catalogue_items.account_id
        AND membership.user_id = NULLIF(current_setting('plugent.actor_id', true), '')::bigint
        AND account.status = 0
        AND membership.role IN (%s)
    )
  SQL

  def self.install(connection, force: nil)
    connection.create_schema('plugent') unless connection.schema_exists?('plugent')
    create_catalogue_table(connection, force)
    add_constraints(connection)
    install_policies(connection)
  end

  def self.create_catalogue_table(connection, force)
    connection.create_table(TABLE, force: force) do |table|
      table.bigint :account_id, null: false
      table.string :kind, limit: 20, null: false
      table.string :name, limit: 255, null: false
      table.string :sku, limit: 80
      table.string :normalized_sku, limit: 240
      table.string :price_mode, limit: 10, null: false
      table.decimal :price_bdt, precision: 12, scale: 2
      table.integer :stock
      table.string :status, limit: 12, default: 'visible', null: false
      table.jsonb :custom_fields, default: {}, null: false
      table.integer :revision, default: 1, null: false
      table.timestamps
      table.index %i[account_id id], name: 'catalogue_items_account_id_id'
      table.index %i[account_id normalized_sku], unique: true, name: 'catalogue_items_account_sku'
    end
  end

  def self.add_constraints(connection)
    connection.add_foreign_key(TABLE, 'public.accounts', name: 'catalogue_items_account_fk')
    connection.add_check_constraint(TABLE, "kind IN ('product', 'service')", name: 'catalogue_items_kind')
    connection.add_check_constraint(TABLE, "status IN ('visible', 'hidden', 'archived')", name: 'catalogue_items_status')
    connection.add_check_constraint(TABLE, 'stock IS NULL OR stock >= 0', name: 'catalogue_items_stock')
    connection.add_check_constraint(
      TABLE,
      "(price_mode = 'fixed' AND price_bdt IS NOT NULL AND price_bdt >= 0) OR (price_mode = 'quote' AND price_bdt IS NULL)",
      name: 'catalogue_items_price'
    )
  end

  def self.install_policies(connection)
    connection.execute('REVOKE ALL ON SCHEMA plugent FROM PUBLIC')
    connection.execute('ALTER TABLE plugent.catalogue_items ENABLE ROW LEVEL SECURITY')
    connection.execute('ALTER TABLE plugent.catalogue_items FORCE ROW LEVEL SECURITY')
    connection.execute("CREATE POLICY catalogue_read ON plugent.catalogue_items FOR SELECT USING (#{format(MEMBER, '0, 1')})")
    connection.execute("CREATE POLICY catalogue_create ON plugent.catalogue_items FOR INSERT WITH CHECK (#{format(MEMBER, '1')})")
  end

  private_class_method :create_catalogue_table, :add_constraints, :install_policies
end
