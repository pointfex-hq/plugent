# frozen_string_literal: true

class Plugent::SetupProfile < ApplicationRecord
  self.table_name = 'plugent.setup_profiles'

  belongs_to :account
  validates :template_key, inclusion: { in: Plugent::Templates::DEFINITIONS.keys + ['blank'] }
  validates :step, inclusion: { in: 1..4 }
end
