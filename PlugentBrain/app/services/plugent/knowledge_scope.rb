# frozen_string_literal: true

module Plugent::KnowledgeScope
  module_function

  def conflict?(entry)
    keys = entry.slice(:account_id, :category, :catalogue_item_id, :variant_id, :topic_id)
    rows = Plugent::Facts.source::KnowledgeEntry.where(keys).where(active: true, private_entry: false).where.not(id: entry.id)
    title = Arel::Nodes::NamedFunction.new('btrim', [Plugent::Facts.source::KnowledgeEntry.arel_table[:title]])
    overlapping(rows, entry).where(Arel::Nodes::NamedFunction.new('lower', [title]).eq(entry.title.to_s.strip.downcase)).exists?
  end

  def overlapping(rows, entry)
    table = Plugent::Facts.source::KnowledgeEntry.arel_table
    rows = rows.where(table[:expires_at].eq(nil).or(table[:expires_at].gt(entry.starts_at || Time.current)))
    rows = rows.where(table[:starts_at].eq(nil).or(table[:starts_at].lt(entry.expires_at))) if entry.expires_at
    rows
  end

  # A missing target remains a stale reference. Never null it into a broader answer.
  def current(scope, variant_id: nil)
    table = Plugent::Facts.source::KnowledgeEntry.arel_table
    now = Time.current
    scope = scope.where(active: true, private_entry: false, lost_variant: false)
                 .where(table[:starts_at].eq(nil).or(table[:starts_at].lteq(now)))
                 .where(table[:expires_at].eq(nil).or(table[:expires_at].gt(now)))
                 .where(table[:topic_id].eq(nil).or(topic_exists(table)))
    return scope.where(variant_id: nil) unless variant_id

    scope = scope.where(variant_id: variant_id) unless variant_id == :any
    scope.where(variant_exists(table))
  end

  def topic_exists(table)
    fields = Plugent::Facts.source::ShopField.arel_table
    kind = Arel::Nodes::InfixOperation.new('->>', fields[:definition], Arel::Nodes.build_quoted('kind'))
    Plugent::Facts.source::ShopField.where(publication: 'published').where(kind.eq('topic'))
                      .where(fields[:account_id].eq(table[:account_id])).where(fields[:id].eq(table[:topic_id]))
                      .where(fields[:revision].eq(table[:topic_revision])).arel.exists
  end

  def variant_exists(table)
    variants = Plugent::Facts.source::CatalogueVariant.arel_table
    Plugent::Facts.source::CatalogueVariant.where.not(options: {}).where(variants[:account_id].eq(table[:account_id]))
                             .where(variants[:id].eq(table[:variant_id])).where(variants[:catalogue_item_id].eq(table[:catalogue_item_id]))
                             .where(variants[:revision].eq(table[:variant_revision])).arel.exists
  end

  def for_variant(account_id, variant_id)
    return Plugent::Facts.source::KnowledgeEntry.none unless variant_id.is_a?(Integer) && variant_id.positive?

    items = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id)
    current(Plugent::Facts.source::KnowledgeEntry.where(account_id: account_id, catalogue_item_id: items.select(:id)), variant_id: variant_id)
  end

  def validate(entry)
    check_conditions(entry) if entry.active? && !entry.private_entry?
    check_links(entry)
    entry.errors.add(:expires_at, :invalid) if entry.starts_at && entry.expires_at && entry.expires_at <= entry.starts_at
  end

  def check_conditions(entry)
    %i[conditions exceptions].each do |field|
      entry.errors.add(field, :invalid) if entry[field].present? && entry.body.to_s.exclude?(entry[field])
    end
  end

  def check_links(entry)
    if entry.lost_variant?
      entry.errors.add(:variant_id, :invalid) if entry.active?
      return
    end

    check_topic(entry) if entry.topic_id || entry.topic_revision
    check_variant(entry) if entry.variant_id || entry.variant_revision
  end

  def check_topic(entry)
    field = Plugent::Facts.source::ShopField.find_by(account_id: entry.account_id, id: entry.topic_id, revision: entry.topic_revision)
    return if field && field.definition['kind'] == 'topic' && field.publication == 'published' &&
              field.definition['scope'] == 'shop'

    entry.errors.add(:topic_id, :invalid)
  end

  def check_variant(entry)
    scope = entry.slice(:account_id, :catalogue_item_id)
    return if entry.catalogue_item_id && Plugent::Facts.source::CatalogueVariant.exists?(scope.merge(id: entry.variant_id, revision: entry.variant_revision))

    entry.errors.add(:variant_id, :invalid)
  end
end
