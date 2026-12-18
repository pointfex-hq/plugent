# frozen_string_literal: true

require_relative '../plugent/fee_confirmation_schema_v1'

class AddPlugentFeeConfirmation < ActiveRecord::Migration[8.0]
  def up
    PlugentFeeConfirmationSchemaV1.install(connection)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, 'Preserve seller fee confirmations'
  end
end
