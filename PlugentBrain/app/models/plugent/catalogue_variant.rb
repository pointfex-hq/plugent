# frozen_string_literal: true

class Plugent::CatalogueVariant < ApplicationRecord
  self.table_name = 'plugent.catalogue_variants'

  belongs_to :account
  belongs_to :catalogue_item, class_name: 'Plugent::CatalogueItem'

  before_validation :normalize_options
  validate :valid_options
  validates :price_bdt, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :stock, numericality: { only_integer: true, in: 0..2_147_483_647 }, allow_nil: true

  before_destroy :withdraw_answers
  after_destroy :refresh_projections
  after_save :store_identity

  attr_writer :reviewed_keys

  def options=(value)
    @options_assigned = true
    super
  end

  def review_field!(field, revision:, value:)
    field.reload
    raise ArgumentError unless field.revision == revision && field.publication == 'published'
    raise ArgumentError unless Plugent::ShopFieldRegistry.applies?(field, catalogue_item, variant: self)

    transaction do
      identity = Plugent::VariantIdentity.find_by!(account_id: account_id, variant_id: id)
      identity.approve!(field, value)
      update!(options: identity.options, revision: self.revision + 1)
    end
  end

  def owner_options
    Plugent::VariantIdentity.find_by(account_id: account_id, variant_id: id)&.ordered_options || options
  end

  private

  def withdraw_answers
    entries = Plugent::KnowledgeEntry.where(account_id: account_id, variant_id: id)
    entries.find_each do |entry|
      entry.update!(active: false, lost_variant: true, variant_id: nil, variant_revision: nil, revision: entry.revision + 1)
    end
  end

  def store_identity
    identity = Plugent::VariantIdentity.find_or_initialize_by(account_id: account_id, variant_id: id)
    identity.capture!(self, reviewed: Array(@reviewed_keys))
    @reviewed_keys = nil
    refresh_projections
    @options_assigned = false
    reload
  rescue ArgumentError
    errors.add(:options, :invalid)
    raise ActiveRecord::RecordInvalid, self
  end

  def refresh_projections
    Plugent::VariantIdentity.refresh!(account_id, catalogue_item_id)
  end

  def normalize_options
    self.options = owner_options if restore_options?
    return unless options.is_a?(Hash) && options.values.all?(String)

    self.options = options.transform_values(&:strip)
    pairs = options.sort.map { |key, value| [key, value.unicode_normalize(:nfkc).downcase] }
    self.option_signature = Digest::SHA256.hexdigest(pairs.to_json)
  end

  def restore_options?
    persisted? && !@options_assigned && !will_save_change_to_options?
  end

  def valid_options
    valid = options.is_a?(Hash) && options.size.between?(1, 6) && options.all? do |key, value|
      /\A[a-z][a-z0-9_]{0,39}\z/.match?(key) && value.is_a?(String) && value.length.between?(1, 80)
    end
    errors.add(:options, :invalid) unless valid
  end
end
