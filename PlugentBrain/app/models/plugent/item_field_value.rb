# frozen_string_literal: true

class Plugent::ItemFieldValue < ApplicationRecord
  self.table_name = 'plugent.item_field_values'

  def self.for_item(item)
    find_or_initialize_by(account_id: item.account_id, catalogue_item_id: item.id)
  end
end
