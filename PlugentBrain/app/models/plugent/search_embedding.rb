# frozen_string_literal: true

# Meaning-search vector for one published record revision (docs/SEARCH-AND-CACHING-PLAN.md B3/B4).
class Plugent::SearchEmbedding < ApplicationRecord
  self.table_name = 'plugent.search_embeddings'
  KINDS = %w[knowledge_entry catalogue_item].freeze

  has_neighbors :embedding, dimensions: Plugent::Assistant::TextEncoder::DIMENSIONS

  belongs_to :account
end
