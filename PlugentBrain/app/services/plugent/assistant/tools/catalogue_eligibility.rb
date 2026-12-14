# frozen_string_literal: true

module Plugent::Assistant::Tools::CatalogueEligibility
  module_function

  def apply(scope, filters)
    cap = filters['max_price_bdt']
    stock_only = filters['in_stock_only'] == true
    return scope unless cap || stock_only

    items = Plugent::CatalogueItem.arel_table
    variants = Plugent::CatalogueVariant.arel_table
    children = child_variants(items, variants)
    price = Arel::Nodes::NamedFunction.new('COALESCE', [variants[:price_bdt], items[:price_bdt]])
    eligible = children.where(public_options(variants)).where(matches(variants, price, cap, stock_only))
    parent = children.arel.exists.not.and(matches(items, items[:price_bdt], cap, stock_only))
    filtered = scope.where(parent.or(eligible.arel.exists))
    cap ? filtered.where(price_mode: 'fixed') : filtered
  end

  def child_variants(items, variants)
    Plugent::CatalogueVariant.where(variants[:account_id].eq(items[:account_id]))
                             .where(variants[:catalogue_item_id].eq(items[:id]))
  end

  def matches(table, price, cap, stock_only)
    predicates = []
    predicates << price.lteq(cap) if cap
    predicates << table[:stock].gt(0) if stock_only
    predicates.reduce(:and)
  end

  def public_options(variants)
    Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS.map do |key|
      quoted = Arel::Nodes.build_quoted(key)
      json_value = Arel::Nodes::InfixOperation.new('->', variants[:options], quoted)
      text_value = Arel::Nodes::InfixOperation.new('->>', variants[:options], quoted)
      string = Arel::Nodes::NamedFunction.new('jsonb_typeof', [json_value]).eq('string')
      string.and(Arel::Nodes::NamedFunction.new('btrim', [text_value]).not_eq(''))
    end.reduce(:or)
  end
end
