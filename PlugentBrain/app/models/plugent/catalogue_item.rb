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

  before_save :prepare_fields, if: :field_write?
  def custom_fields=(value)
    @fields_assigned = true
    super
  end
  after_update :refresh_variants, if: :saved_change_to_category?
  after_save :save_private_fields

  attr_writer :reviewed_keys

  def review_field!(field, revision:, value:)
    field.reload
    raise ArgumentError unless field.account_id == account_id && field.revision == revision && field.publication == 'published'

    @reviewed_key = field.storage_key
    update!(custom_fields: owner_fields.merge(@reviewed_key => value), revision: self.revision + 1)
  ensure
    @reviewed_key = nil
  end

  def owner_fields
    private_values = Plugent::ItemFieldValue.for_item(self).entries
    private_values.fetch('legacy', {}).merge(custom_fields).merge(private_values.fetch('values', {}))
  end

  private

  def refresh_variants
    Plugent::VariantIdentity.refresh!(account_id, id)
  end

  def field_write?
    @fields_assigned || will_save_change_to_custom_fields? || will_save_change_to_category?
  end

  def prepare_fields
    fields = @fields_assigned || will_save_change_to_custom_fields? ? custom_fields : owner_fields
    @private_fields, projected = Plugent::ShopFieldRegistry.partition(self, fields, reviewed: @reviewed_keys || [@reviewed_key])
    self[:custom_fields] = projected
  rescue ArgumentError
    errors.add(:custom_fields, :invalid)
    raise ActiveRecord::RecordInvalid, self
  end

  def save_private_fields
    return unless @private_fields

    record = Plugent::ItemFieldValue.for_item(self)
    record.update!(entries: @private_fields) if @private_fields.values.any?(&:any?) || record.persisted?
    @reviewed_keys = nil
    @private_fields = nil
    @fields_assigned = false
  end

  def normalize_sku
    self.sku = sku&.strip.presence
    self.normalized_sku = sku&.unicode_normalize(:nfkc)&.downcase
  end
end
