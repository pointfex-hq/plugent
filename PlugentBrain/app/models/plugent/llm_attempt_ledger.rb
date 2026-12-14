# frozen_string_literal: true

class Plugent::LlmAttemptLedger < ApplicationRecord
  self.table_name = 'plugent.llm_attempt_ledgers'

  STATES = %w[reserved dispatching settled cancelled_before_dispatch unknown].freeze

  belongs_to :account

  validates :turn_id, presence: true, length: { maximum: 64 }
  validates :attempt_no, numericality: { only_integer: true, greater_than: 0 }
  validates :profile_key, presence: true, length: { maximum: 64 }
  validates :profile_fingerprint, presence: true, length: { maximum: 64 }
  validates :provider, presence: true, length: { maximum: 32 }
  validates :model, presence: true, length: { maximum: 120 }
  validates :state, inclusion: { in: STATES }
  validates :period_date, presence: true
  validates :period_month, presence: true, format: { with: /\A\d{4}-\d{2}\z/ }
  validates :reserved_micro_bdt, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :settled_micro_bdt, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validates :usd_to_bdt_rate, numericality: { greater_than: 0 }
  validates :conversion_rule, presence: true, length: { maximum: 64 }
  validates :input_rate_usd_per_m, numericality: { greater_than_or_equal_to: 0 }
  validates :output_rate_usd_per_m, numericality: { greater_than_or_equal_to: 0 }
end
