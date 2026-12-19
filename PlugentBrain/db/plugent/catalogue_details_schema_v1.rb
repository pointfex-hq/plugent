# frozen_string_literal: true

# This slice stores bounded, sanitized images transactionally in PostgreSQL.
module PlugentCatalogueDetailsSchemaV1
  ITEMS = 'plugent.catalogue_items'
  VARIANTS = 'plugent.catalogue_variants'
  IMAGES = 'plugent.catalogue_images'

  def self.install(connection, force: nil)
    create_detail_columns(connection)
    create_variants(connection, force)
    create_images(connection, force)
    connection.execute("CREATE POLICY catalogue_update ON #{ITEMS} FOR UPDATE USING (#{owner_policy}) WITH CHECK (#{owner_policy})")
    %w[catalogue_variants catalogue_images].each { |table| protect_child_table(connection, table) }
  end

  def self.create_detail_columns(connection)
    connection.add_column(ITEMS, :description, :text, null: false, default: '')
    connection.add_column(ITEMS, :category, :string, limit: 100)
    connection.add_index(ITEMS, %i[account_id id], unique: true, name: 'catalogue_items_parent_key')
  end

  def self.create_variants(connection, force)
    connection.create_table(VARIANTS, force: force) do |table|
      table.bigint :account_id, null: false
      table.bigint :catalogue_item_id, null: false
      table.jsonb :options, null: false
      table.string :option_signature, limit: 64, null: false
      table.decimal :price_bdt, precision: 12, scale: 2
      table.integer :stock
      table.integer :revision, null: false, default: 1
      table.timestamps
      table.index %i[account_id catalogue_item_id option_signature], unique: true, name: 'catalogue_variant_unique_options'
    end
    connection.add_check_constraint(VARIANTS, 'price_bdt IS NULL OR price_bdt >= 0', name: 'catalogue_variant_price')
    connection.add_check_constraint(VARIANTS, 'stock IS NULL OR stock >= 0', name: 'catalogue_variant_stock')
  end

  def self.create_images(connection, force)
    connection.create_table(IMAGES, id: :uuid, default: -> { 'gen_random_uuid()' }, force: force) do |table|
      table.bigint :account_id, null: false
      table.bigint :catalogue_item_id, null: false
      table.binary :bytes, null: false
      table.integer :byte_count, null: false
      table.timestamps
      table.index %i[account_id catalogue_item_id], name: 'catalogue_images_parent'
    end
    connection.add_check_constraint(
      IMAGES, 'byte_count = octet_length(bytes) AND byte_count BETWEEN 1 AND 5242880', name: 'catalogue_images_bounded_bytes'
    )
  end

  def self.owner_policy
    format(PlugentCatalogueSchemaV1::MEMBER, '1')
  end

  def self.child_policy(table, roles)
    scope = format(PlugentCatalogueSchemaV1::MEMBER.gsub('catalogue_items.account_id', "#{table}.account_id"), roles)
    <<~SQL.squish
      #{scope} AND EXISTS (
        SELECT 1 FROM plugent.catalogue_items parent
        WHERE parent.account_id = #{table}.account_id
          AND parent.id = #{table}.catalogue_item_id
          AND parent.status <> 'archived'
      )
    SQL
  end

  def self.protect_child_table(connection, table)
    qualified = "plugent.#{table}"
    connection.add_foreign_key(qualified, ITEMS, column: %i[account_id catalogue_item_id], primary_key: %i[account_id id])
    connection.execute("ALTER TABLE #{qualified} ENABLE ROW LEVEL SECURITY")
    connection.execute("ALTER TABLE #{qualified} FORCE ROW LEVEL SECURITY")
    connection.execute("CREATE POLICY member_read ON #{qualified} FOR SELECT USING (#{child_policy(table, '0, 1')})")
    owner = child_policy(table, '1')
    connection.execute("CREATE POLICY owner_write ON #{qualified} USING (#{owner}) WITH CHECK (#{owner})")
  end

  private_class_method :create_detail_columns, :create_variants, :create_images, :owner_policy, :child_policy, :protect_child_table
end
