# frozen_string_literal: true

require_relative '../plugent/option_order_schema_v1'

class AddPlugentOptionOrder < ActiveRecord::Migration[8.0]
  def up
    PlugentOptionOrderSchemaV1.install(connection)
  end

  def down
    remove_column 'plugent.variant_identities', :option_order
  end
end
