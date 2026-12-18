# frozen_string_literal: true

class Plugent::ImportSkuCheck
  def initialize(account, skus)
    @items = Plugent::CatalogueItem.where(account_id: account.id, normalized_sku: skus).index_by(&:normalized_sku)
    scope = { account_id: account.id, catalogue_item_id: @items.values.map(&:id) }
    @private_fields = Plugent::ItemFieldValue.where(scope).pluck(:catalogue_item_id, :entries).to_h
    variants = Plugent::CatalogueVariant.where(scope).to_a
    @variants = variants.group_by(&:catalogue_item_id)
    @options = Plugent::VariantIdentity.where(account_id: account.id, variant_id: variants.map(&:id)).pluck(:variant_id, :options).to_h
    @seen = Set.new
  end

  def classify(attributes)
    sku = attributes.delete('normalized_sku')
    return unless sku

    item = @items[sku]
    return if !item && @seen.add?(sku)

    [item && unchanged?(item, attributes) ? 'unchanged' : 'duplicate_sku', item&.id]
  end

  private

  def unchanged?(item, attrs)
    fields = @private_fields.fetch(item.id, {})
    values = fields.fetch('legacy', {}).merge(item.custom_fields).merge(fields.fetch('values', {}))
    keys = %w[name sku kind price_mode category stock]
    item.status != 'archived' && keys.all? { |key| item[key] == attrs[key] } &&
      item.price_bdt == amount(attrs) && values == attrs['custom_fields'] && same_variants?(item, attrs)
  end

  def amount(attrs)
    BigDecimal(attrs['price_bdt']) if attrs['price_bdt']
  end

  def same_variants?(item, attrs)
    stored = @variants.fetch(item.id, []).map { |v| [@options.fetch(v.id, v.options), v.price_bdt, v.stock] }
    incoming = attrs.fetch('variants', []).map { |v| [v['options'], amount(v), v['stock']] }
    stored.tally == incoming.tally
  end
end
