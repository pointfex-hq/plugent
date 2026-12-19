# frozen_string_literal: true

class Plugent::LlmPlatformBudget < ApplicationRecord
  self.table_name = 'plugent.llm_platform_budgets'

  PERIOD_KINDS = %w[daily monthly].freeze

  validates :period_kind, inclusion: { in: PERIOD_KINDS }
  validates :period_key, presence: true, length: { maximum: 10 }
  validates :reserved_micro_bdt, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :settled_micro_bdt, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
end
