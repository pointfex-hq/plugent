# frozen_string_literal: true

module PlugentFeeConfirmationSchemaV1
  def self.install(connection)
    connection.add_column('plugent.business_settings', :flat_fee_confirmed, :boolean, default: false, null: false)
  end
end
