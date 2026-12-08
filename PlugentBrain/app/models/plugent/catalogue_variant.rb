# frozen_string_literal: true

class Plugent::CatalogueVariant < ApplicationRecord
  self.table_name = 'plugent.catalogue_variants'

  belongs_to :account
  belongs_to :catalogue_item, class_name: 'Plugent::CatalogueItem'

  before_validation :normalize_options
  validate :valid_options
  validates :price_bdt, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :stock, numericality: { only_integer: true, in: 0..2_147_483_647 }, allow_nil: true

  private

  def normalize_options
    return unless options.is_a?(Hash) && options.values.all?(String)

    self.options = options.transform_values(&:strip)
    pairs = options.sort.map { |key, value| [key, value.unicode_normalize(:nfkc).downcase] }
    self.option_signature = Digest::SHA256.hexdigest(pairs.to_json)
  end

  def valid_options
    valid = options.is_a?(Hash) && options.size.between?(1, 6) && options.all? do |key, value|
      /\A[a-z][a-z0-9_]{0,39}\z/.match?(key) && value.is_a?(String) && value.length.between?(1, 80)
    end
    errors.add(:options, :invalid) unless valid
  end
end
