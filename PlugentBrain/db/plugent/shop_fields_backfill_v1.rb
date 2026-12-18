# frozen_string_literal: true

module PlugentShopFieldsBackfillV1
  PUBLIC_KEYS = %w[size colour color ram_gb warranty_months portion allergens shade volume_ml material unit duration_minutes].freeze

  def self.item_values
    ItemValue.reset_column_information
    Item.find_each do |item|
      legacy = item.custom_fields.except(*PUBLIC_KEYS.excluding('color'), 'assistant_aliases')
      next if legacy.empty?

      ItemValue.create!(account_id: item.account_id, catalogue_item_id: item.id, entries: { legacy: legacy })
      item.custom_fields = item.custom_fields.except(*legacy.keys)
      item.save!(touch: false)
    end
  end

  def self.seed_definitions
    Field.reset_column_information
    Item.where(status: 'visible').find_each do |item|
      item.custom_fields.each_key do |key|
        next if key == 'assistant_aliases'

        Field.find_or_create_by!(account_id: item.account_id, storage_key: key) do |field|
          type = %w[ram_gb volume_ml warranty_months duration_minutes].include?(key) ? 'integer' : 'text'
          field.publication = 'published'
          field.definition = { label: key, meaning: key, type: type, kind: 'attribute', scope: 'shop', uses: ['display'], choices: [], aliases: [] }
        end
      end
    end
  end

  def self.variants
    [Identity, Variant, Item].each(&:reset_column_information)
    Item.find_each do |item|
      rows = Variant.where(account_id: item.account_id, catalogue_item_id: item.id)
      groups = rows.group_by { |row| fingerprint(row.options.slice(*PUBLIC_KEYS).compact_blank) }
      groups.each_value do |group|
        group.each do |row|
          Identity.create!(account_id: item.account_id, variant_id: row.id, options: row.options)
          row.options = group.one? ? row.options.slice(*PUBLIC_KEYS).compact_blank : {}
          row.save!(touch: false)
        end
      end
    end
  end

  def self.check_visibility!(connection)
    [Variant, Item].each do |model|
      function = Arel::Nodes::NamedFunction.new('row_security_active', [Arel::Nodes.build_quoted(model.table_name)])
      raise 'Migration role cannot read protected catalogue' if connection.select_value(Arel::SelectManager.new.project(function))
    end
  end

  # Migration-only models avoid application callbacks and future validations.
  def self.record(table)
    Class.new(ActiveRecord::Base) { self.table_name = table }
  end

  Item = record('plugent.catalogue_items')
  Variant = record('plugent.catalogue_variants')
  Identity = record('plugent.variant_identities')
  ItemValue = record('plugent.item_field_values')
  Field = record('plugent.shop_fields')

  def self.fingerprint(options)
    options.map { |k, v| [k == 'color' ? 'colour' : k, v.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0123456789').downcase.squish] }.sort
  end
end
