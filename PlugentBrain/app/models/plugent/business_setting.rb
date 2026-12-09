# frozen_string_literal: true

class Plugent::BusinessSetting < ApplicationRecord
  self.table_name = 'plugent.business_settings'

  belongs_to :account
  validates :language, inclusion: { in: %w[en bn] }
  validates :tone, inclusion: { in: %w[friendly professional] }
  validates :delivery_fee_bdt, numericality: { greater_than_or_equal_to: 0 }
  validates :delivery_fee_inside_dhaka_bdt, :delivery_fee_outside_dhaka_bdt, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :instructions, length: { maximum: 4_000 }
end
