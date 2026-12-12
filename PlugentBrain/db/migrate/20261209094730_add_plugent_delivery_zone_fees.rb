# frozen_string_literal: true

class AddPlugentDeliveryZoneFees < ActiveRecord::Migration[7.1]
  TABLE = 'plugent.business_settings'
  COLUMNS = %i[delivery_fee_inside_dhaka_bdt delivery_fee_outside_dhaka_bdt].freeze

  def up
    missing = COLUMNS.reject { |column| column_exists?(TABLE, column) }
    return if missing.empty?

    change_table TABLE, bulk: true do |table|
      missing.each { |column| table.decimal column, precision: 12, scale: 2 }
    end
  end

  def down
    existing = COLUMNS.select { |column| column_exists?(TABLE, column) }
    return if existing.empty?

    remove_columns TABLE, *existing
  end
end
