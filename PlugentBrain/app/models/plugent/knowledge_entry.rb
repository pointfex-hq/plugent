# frozen_string_literal: true

class Plugent::KnowledgeEntry < ApplicationRecord
  self.table_name = 'plugent.knowledge_entries'
  KINDS = %w[faq policy hours delivery other].freeze

  belongs_to :account
  validates :kind, inclusion: { in: KINDS }
  validates :title, presence: true, length: { maximum: 200 }
  validates :body, presence: true, length: { maximum: 8_000 }
end
