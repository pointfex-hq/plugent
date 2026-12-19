# frozen_string_literal: true

require_relative '../plugent/shop_fields_schema_v1'

class AddPlugentShopFields < ActiveRecord::Migration[8.0]
  def up
    PlugentShopFieldsSchemaV1.install(connection)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Retain private identities during application rollback'
  end
end
