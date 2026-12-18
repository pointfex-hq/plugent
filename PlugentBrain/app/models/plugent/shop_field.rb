# frozen_string_literal: true

class Plugent::ShopField < ApplicationRecord
  self.table_name = 'plugent.shop_fields'
  attr_readonly :account_id, :storage_key

  validates :publication, inclusion: { in: %w[draft private published retired] }
  validates :storage_key, format: { with: /\Af_[0-9a-f]{32}\z/ }, on: :create
  validate :validate_definition
  validate :validate_names
  before_validation :revise, on: :update

  after_update :withdraw_values, if: :saved_change_to_publication?

  def decode(value)
    Plugent::FieldValue.decode(definition.fetch('type'), value, choices: definition.fetch('choices', []))
  end

  def names
    [definition['label'], *definition['aliases']].map { |s| s.to_s.unicode_normalize(:nfkc).strip.downcase }
  end

  private

  def withdraw_values
    return unless publication_before_last_save == 'published'

    items = Plugent::CatalogueItem
    items.where(account_id: account_id).where(contains_field(items.arel_table[:custom_fields])).find_each do |item|
      item.update!(custom_fields: item.owner_fields, revision: item.revision + 1)
    end
    refresh_variants
  end

  def refresh_variants
    table = Plugent::CatalogueVariant.arel_table
    affected = contains_field(table[:options]).or(contains_field(table[:published_fields]))
    variants = Plugent::CatalogueVariant.where(account_id: account_id).where(affected)
    variants.distinct.pluck(:catalogue_item_id).each { |item_id| Plugent::VariantIdentity.refresh!(account_id, item_id) }
  end

  def contains_field(column)
    Arel::Nodes::NamedFunction.new('jsonb_exists', [column, Arel::Nodes.build_quoted(storage_key)])
  end

  def revise
    errors.add(:publication, :invalid) if publication_was == 'retired'
    self.revision = revision_in_database + 1
    semantic_change = definition.is_a?(Hash) && definition_was.except('label', 'aliases') != definition.except('label', 'aliases')
    self.publication = 'draft' if semantic_change && publication == 'published'
    self.value_revision = revision if semantic_change || publication_changed?
  end

  def validate_definition
    errors.add(:definition, :invalid) unless Plugent::ShopFieldDefinition.valid?(definition)
  end

  def validate_names
    return if errors.any?

    peers = self.class.where(account_id: account_id).where.not(id: id).where.not(publication: 'retired')
    errors.add(:definition, :taken) if names.uniq != names || peers.any? { |peer| peer.names.intersect?(names) }
  end
end
