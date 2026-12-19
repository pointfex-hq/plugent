# frozen_string_literal: true

class Plugent::KnowledgeEntry < ApplicationRecord
  self.table_name = 'plugent.knowledge_entries'
  KINDS = %w[faq policy hours delivery other].freeze
  MAX_ALIASES = 8
  ALIAS_LENGTH = 80

  belongs_to :account
  belongs_to :catalogue_item, class_name: 'Plugent::CatalogueItem', optional: true

  normalizes :category, with: ->(value) { value.unicode_normalize(:nfkc).squish.downcase.presence }
  normalizes :aliases, with: ->(values) { values.map { |value| value.unicode_normalize(:nfkc).downcase.squish }.reject(&:blank?).uniq }
  validates :kind, inclusion: { in: KINDS }
  validates :title, presence: true, length: { maximum: 200 }
  validates :body, presence: true, length: { maximum: 8_000 }
  validates :category, length: { maximum: 100 }, allow_nil: true
  validates :expires_at, presence: true, if: :timed_offer?
  validates :category, absence: true, if: :catalogue_item_id?
  validate :catalogue_item_belongs_to_shop, if: :catalogue_item_id?
  validate :bounded_aliases
  validate { Plugent::KnowledgeScope.validate(self) }
  validates :conditions, :exceptions, length: { maximum: 1000 }

  # The legacy active flag is the publication state. Existing active entries remain published.
  scope :published_for_reply, lambda {
    Plugent::KnowledgeScope.current(all)
  }

  def self.eligible_for_assistant(account_id)
    published = where(account_id: account_id).published_for_reply
    visible_items = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id)
    published.where(catalogue_item_id: nil).or(published.where(catalogue_item_id: visible_items.select(:id)))
  end

  def publication_status
    return 'private' if private_entry?
    return 'inactive' unless active?
    return 'scheduled' if starts_at && starts_at > Time.current
    return 'expired' if expires_at && expires_at <= Time.current

    'published'
  end

  def self.applicable_to(item)
    shop_wide = where(catalogue_item_id: nil, category: nil)
    return shop_wide unless item

    eligible = shop_wide.or(where(catalogue_item_id: item.id))
    return eligible if item.category.blank?

    eligible.or(where(catalogue_item_id: nil, category: item.category))
  end

  private

  def bounded_aliases
    return if aliases&.size.to_i <= MAX_ALIASES && Array(aliases).all? { |value| value.length <= ALIAS_LENGTH }

    errors.add(:aliases, :invalid)
  end

  def catalogue_item_belongs_to_shop
    return if Plugent::Facts.source::CatalogueItem.where(account_id: account_id).where.not(status: 'archived').exists?(catalogue_item_id)

    errors.add(:catalogue_item_id, :invalid)
  end
end
