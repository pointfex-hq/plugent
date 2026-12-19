# frozen_string_literal: true

module Plugent::Assistant::Agent::ToolProjection
  CATALOGUE_TOOLS = %w[search_catalogue get_product_details].freeze

  module_function

  def for_provider(name, payload)
    cleaned = payload.is_a?(Hash) ? payload.except(:internal_meta, 'internal_meta') : payload
    return cleaned unless CATALOGUE_TOOLS.include?(name)

    without_stock(cleaned)
  end

  def without_stock(value)
    case value
    when Hash then value.except(:stock, 'stock').transform_values { |entry| without_stock(entry) }
    when Array then value.map { |entry| without_stock(entry) }
    else value
    end
  end
end
