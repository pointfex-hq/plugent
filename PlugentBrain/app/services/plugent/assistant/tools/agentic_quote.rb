# frozen_string_literal: true

class Plugent::Assistant::Tools::AgenticQuote < Plugent::Assistant::Tools::CalculateQuote
  private

  def delivery_reader = Plugent::Assistant::Tools::AgenticDelivery.new

  def calculate(account_id, grouped, location)
    valid = []
    issues = []
    grouped.each do |(item_id, variant_id), quantity|
      row = verified_line(account_id, item_id, variant_id, quantity)
      if row.is_a?(String)
        issues << rejected_line(account_id, item_id, variant_id, quantity, row)
      else
        valid << row
      end
    end
    unless issues.empty?
      return { ok: false, error: issues.first[:error], message: 'Report the constraint. Alternatives are separate choices. No final total is available.',
               data: { rejected_lines: issues, lines: valid.pluck(:line), currency: 'BDT',
                       partial_subtotal_bdt: (Plugent::Money.format(valid.sum { |row| row[:subtotal] }) if valid.any?) },
               sources: valid.flat_map { |row| row[:sources] } }
    end

    delivery = delivery_for(account_id, valid, location)
    result = priced_quote(account_id, valid, delivery, location)
    if result.dig(:data, :offer_unresolved) || unresolved_offer?(account_id, valid, result.dig(:internal_meta, :offer))
      result[:data].merge!(offer_unresolved: true, discount_bdt: nil, total_bdt: nil)
    end
    data = result.fetch(:data)
    fees = Plugent::Assistant::Tools::AgenticDelivery.zone_fees(delivery.fetch(:data))
    if fees.any? && !data[:offer_unresolved]
      net = BigDecimal(data.fetch(:subtotal_bdt)) - BigDecimal(data.fetch(:discount_bdt))
      data[:conditional_totals_bdt] = fees.transform_values { |fee| Plugent::Money.format(net + BigDecimal(fee)) }
      data[:needs_zone_choice] = true
    end
    result[:data][:delivery_status] = delivery.dig(:data, :zone) || delivery.dig(:data, :mode) || 'policy_review'
    result
  end

  def line_payload(item, variant, quantity)
    result = super
    return result if result.is_a?(String)

    line = result.fetch(:line)
    label = result.dig(:variant_meta, :options)&.values&.join(' / ')
    line.merge!(item_name: item.name, variant_label: label, line_total_bdt: line.fetch(:subtotal_bdt))
    result
  end

  # Same repeatable-read snapshot as verified_line. Never echo an unverified variant.
  def rejected_line(account_id, item_id, variant_id, quantity, error)
    issue = { error: error, status: error, quantity: quantity }
    return issue if error == 'item_unavailable'

    item = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id).find_by(id: item_id)
    return issue unless item

    issue.merge!(item_id: item.id, item_name: item.name)
    return issue if error == 'price_unavailable'

    variants = Plugent::Facts.source::CatalogueVariant.where(account_id: account_id, catalogue_item_id: item.id)
    rows = variants.order(:id).filter_map do |variant|
      next unless public_variant?(variant)

      { id: variant.id, options: Plugent::CatalogueFields.public_variant_options(variant.options), stock: variant.stock }
    end
    selected = rows.find { |v| v[:id] == variant_id }
    issue.merge!(variant_id: selected[:id], options: selected[:options]) if selected
    if error == 'quantity_unavailable'
      stock = selected ? selected[:stock] : item.stock
      issue.merge!(available_stock: stock, status: stock.zero? ? 'out_of_stock' : 'insufficient_stock')
    end
    issue.merge(Plugent::Assistant::Tools::AgenticDetails.alternatives(rows, except_id: variant_id))
  end

  # An active offer outside the calculator's executable contract is evidence
  # to read, never a discount amount to guess. Ignore unrelated item scopes.
  def unresolved_offer?(account_id, rows, applied_id)
    source = Plugent::Facts.source
    ids = rows.map { |row| row.dig(:line, :item_id) }
    variant_ids = rows.filter_map { |row| row.dig(:line, :variant_id) }
    scope = source::KnowledgeEntry.where(account_id: account_id, timed_offer: true, catalogue_item_id: [nil, *ids])
    offers = Plugent::KnowledgeScope.current(scope)
    offers = offers.or(Plugent::KnowledgeScope.current(scope, variant_id: variant_ids)) if variant_ids.any?
    offers = offers.where.not(id: applied_id) if applied_id
    return false unless offers.exists?

    categories = source::CatalogueItem.visible_to_assistant(account_id).where(id: ids).pluck(:category).compact.map(&:downcase)
    offers.where(category: [nil, '', *categories]).any? do |entry|
      !Plugent::Assistant::CartOffer.valid?(entry)
    end
  end
end
