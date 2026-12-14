# frozen_string_literal: true

class Plugent::LlmRuntimeControl < ApplicationRecord
  self.table_name = 'plugent.llm_runtime_controls'

  validates :singleton_key, presence: true, uniqueness: true
  validates :generation, numericality: { only_integer: true, greater_than: 0 }
end
