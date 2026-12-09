# frozen_string_literal: true

class AddPlugentDeliveryZoneFees < ActiveRecord::Migration[7.1]
  def change
    change_table 'plugent.business_settings', bulk: true do |table|
      table.decimal :delivery_fee_inside_dhaka_bdt, precision: 12, scale: 2
      table.decimal :delivery_fee_outside_dhaka_bdt, precision: 12, scale: 2
    end
  end
end
