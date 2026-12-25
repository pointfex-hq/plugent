# frozen_string_literal: true

module Plugent::Assistant::Agent::ToolProjection
  CATALOGUE_TOOLS = %w[search_catalogue get_product_details].freeze

  module_function

  def for_provider(name, payload)
    cleaned = payload.is_a?(Hash) ? payload.except(:internal_meta, 'internal_meta') : payload
    return cleaned unless CATALOGUE_TOOLS.include?(name)

    without_stock(cleaned)
  end

  # Keep ranking, identity and coverage flags. Source revisions still belong
  # to the registry and the trace. A search cannot authorize a seller claim.
  def discovery(payload)
    return payload unless payload[:ok] && payload[:data].is_a?(Hash)

    rows = payload[:data][:items]
    return payload unless rows.is_a?(Array) && rows.all?(Hash)

    keys = %i[id name sku category kind variant_count]
    keys += %i[sort_price_bdt attribute_hints] if %w[price_asc price_desc].include?(payload[:data][:sort])
    identities = rows.map { |row| row.slice(*keys).compact }
    payload.except(:sources).merge(data: payload[:data].merge(items: identities))
  end

  def without_stock(value)
    case value
    when Hash then value.except(:stock, 'stock').transform_values { |entry| without_stock(entry) }
    when Array then value.map { |entry| without_stock(entry) }
    else value
    end
  end
end
