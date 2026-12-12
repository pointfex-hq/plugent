# frozen_string_literal: true

class Plugent::CatalogueItem < ApplicationRecord
  self.table_name = 'plugent.catalogue_items'

  belongs_to :account
  before_validation :normalize_sku

  validates :description, length: { maximum: 4_000 }
  validates :category, length: { maximum: 100 }, allow_nil: true
  validates :status, inclusion: { in: %w[visible hidden archived] }
  validates :kind, inclusion: { in: %w[product service] }
  validates :name, presence: true, length: { maximum: 255 }
  validates :sku, length: { maximum: 80 }, allow_nil: true
  validates :normalized_sku, length: { maximum: 240 }, allow_nil: true
  validates :price_mode, inclusion: { in: %w[fixed quote] }
  validates :price_bdt, numericality: { greater_than_or_equal_to: 0 }, if: -> { price_mode == 'fixed' }
  validates :price_bdt, absence: true, if: -> { price_mode == 'quote' }
  validates :stock, numericality: { only_integer: true, in: 0..2_147_483_647 }, allow_nil: true

  scope :visible_to_assistant, ->(account_id) { where(account_id: account_id, status: 'visible') }

  private

  def normalize_sku
    self.sku = sku&.strip.presence
    self.normalized_sku = sku&.unicode_normalize(:nfkc)&.downcase
  end
end
