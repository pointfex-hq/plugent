# frozen_string_literal: true

module PlugentOptionOrderSchemaV1
  def self.install(connection)
    connection.add_column('plugent.variant_identities', :option_order, :string, array: true, null: false, default: [])
  end
end
