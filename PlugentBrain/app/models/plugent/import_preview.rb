# frozen_string_literal: true

class Plugent::ImportPreview < ApplicationRecord
  self.table_name = 'plugent.import_previews'

  belongs_to :account
  belongs_to :initiator, class_name: 'User'
end
