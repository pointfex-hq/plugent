# frozen_string_literal: true

class Plugent::KnowledgeGap < ApplicationRecord
  self.table_name = 'plugent.knowledge_gaps'

  scope :open, -> { where(dismissed_at: nil) }
end
