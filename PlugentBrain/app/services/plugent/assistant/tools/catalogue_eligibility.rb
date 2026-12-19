# frozen_string_literal: true

module Plugent::Assistant::Tools::CatalogueEligibility
  module_function

  def apply(scope, filters)
    cap = filters['max_price_bdt']
    stock_only = filters['in_stock_only'] == true
    options = filters.fetch('variant_options', [])
    return scope.none if options.any? { |key, value| key.blank? || value.blank? }
    return scope unless cap || stock_only || options.any?

    items = Plugent::Facts.source::CatalogueItem.arel_table
    variants = Plugent::Facts.source::CatalogueVariant.arel_table
    children = child_variants(items, variants)
    price = Arel::Nodes::NamedFunction.new('COALESCE', [variants[:price_bdt], items[:price_bdt]])
    eligible = children.where(public_options(variants)).where(matches(variants, price, cap, stock_only))
    options.each do |key, value|
      extracted = Arel::Nodes::InfixOperation.new('->>', variants[:options], Arel::Nodes.build_quoted(key))
      eligible = eligible.where(Plugent::Assistant::Tools::SearchText.normalized(Arel::Nodes::NamedFunction.new('lower', [extracted])).eq(value))
    end
    predicate = eligible.arel.exists
    if options.empty?
      predicate = children.arel.exists.not.and(matches(items, items[:price_bdt], cap, stock_only)).or(predicate)
    end
    filtered = scope.where(predicate)
    cap ? filtered.where(price_mode: 'fixed') : filtered
  end

  def child_variants(items, variants)
    Plugent::Facts.source::CatalogueVariant.where(variants[:account_id].eq(items[:account_id]))
                             .where(variants[:catalogue_item_id].eq(items[:id]))
  end

  def matches(table, price, cap, stock_only)
    predicates = []
    predicates << price.lteq(cap) if cap
    predicates << table[:stock].gt(0) if stock_only
    predicates.reduce(:and) || table[:id].not_eq(nil)
  end

  def public_options(variants)
    # B04 stores only selectable options in this projection. Private tuples live under owner-only RLS.
    variants[:options].not_eq({})
  end
end
