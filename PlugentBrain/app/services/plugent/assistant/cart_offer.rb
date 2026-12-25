# frozen_string_literal: true

# Only this complete, shop-wide rule is executable. Free-form prose never changes a price.
module Plugent::Assistant::CartOffer
  TITLE = 'Cart discount'
  RULE = /\A([1-9]\d?)% off from BDT ([1-9]\d{0,6})\z/

  module_function

  def current(account_id, subtotal)
    entries = Plugent::Facts.source::KnowledgeEntry.eligible_for_assistant(account_id)
                            .where(title: TITLE, kind: 'policy', catalogue_item_id: nil, category: [nil, '']).limit(2).to_a
    return { discount: BigDecimal('0') } if entries.empty?

    entry = entries.first
    rule = RULE.match(entry.body)
    return { discount: BigDecimal('0'), unresolved: true } unless entries.one? && valid?(entry) && rule
    return { discount: BigDecimal('0') } if subtotal < rule[2].to_i

    source = { kind: 'faq', id: entry.id, revision: entry.revision, label: TITLE, fields_used: %w[title body expires_at] }
    { discount: (subtotal * rule[1].to_i / 100).round(2, :half_up), source: source, expires_at: entry.expires_at.to_i }
  end

  def valid?(entry)
    entry.title == TITLE && entry.kind == 'policy' && entry.timed_offer && entry.expires_at.present? &&
      entry.catalogue_item_id.nil? && entry.category.blank? && entry.conditions.blank? && entry.exceptions.blank? &&
      entry.topic_id.nil? && RULE.match?(entry.body)
  end
end
