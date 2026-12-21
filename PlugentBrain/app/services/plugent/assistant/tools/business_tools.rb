# frozen_string_literal: true

class Plugent::Assistant::Tools::BusinessTools
  TOOL_SPECS = [
    {
      name: 'list_catalogue_overview',
      description: 'Discover published shop categories and custom field keys before searching an unfamiliar catalogue.',
      klass: Plugent::Assistant::Tools::ListCatalogueOverview
    },
    {
      name: 'search_catalogue',
      description: 'Search visible shop products and services by name, SKU, category, description, custom attributes, or variants. Use variant_options for exact field/value pairs all on the same option.',
      klass: Plugent::Assistant::Tools::SearchCatalogue, timed: true
    },
    {
      name: 'get_product_details',
      description: 'Fetch details for one visible product or service by item_id or SKU (description, custom attributes, variants, price, stock). ' \
                   'Pass variant_query (e.g. "Black L") when checking a specific variant or when variants_truncated is true.',
      klass: Plugent::Assistant::Tools::GetProductDetails
    },
    {
      name: 'search_shop_knowledge',
      description: 'Search active public shop policies, FAQs, opening hours, showroom addresses, and published offers. ' \
                   'When enabled, full_body with limit 1 reads an incomplete body without clipping; normal tool byte limits apply.',
      klass: Plugent::Assistant::Tools::SearchShopKnowledge, timed: true
    },
    {
      name: 'calculate_quote',
      description: 'Verify a BDT quote for buyer quantities and selected IDs. Return a subtotal if delivery is unknown.',
      klass: Plugent::Assistant::Tools::CalculateQuote
    },
    {
      name: 'get_delivery_fee',
      description: 'Return configured flat or inside/outside Dhaka delivery fees; only ask for a location when zoned fees require it.',
      klass: Plugent::Assistant::Tools::GetDeliveryFee
    }
  ].freeze

  def self.default_registry
    register_all(Plugent::Assistant::Agent::ToolRegistry.new)
  end

  def self.register_all(registry)
    TOOL_SPECS.each do |spec|
      handler = spec.fetch(:klass).new
      timed = spec.fetch(:timed, false)
      registry.register(
        name: spec.fetch(:name),
        description: spec.fetch(:description),
        parameters: spec.fetch(:klass)::SCHEMA,
        read_only: true, timed: timed
      ) do |arguments:, context:, **options|
        handler.call(arguments: arguments, context: context, **options)
      end
    end
    registry
  end
end
