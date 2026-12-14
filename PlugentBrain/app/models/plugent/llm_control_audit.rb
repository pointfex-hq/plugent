# frozen_string_literal: true

class Plugent::LlmControlAudit < ApplicationRecord
  self.table_name = 'plugent.llm_control_audits'

  ACTIONS = %w[verify activate restore pause resume drain_timeout].freeze
  OUTCOMES = %w[ok rejected timeout].freeze

  validates :actor_id, presence: true
  validates :action, inclusion: { in: ACTIONS }
  validates :outcome, inclusion: { in: OUTCOMES }
end
