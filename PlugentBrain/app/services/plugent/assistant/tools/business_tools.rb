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
                   'Use variant_query for options, fields for detail labels or keys, and cursor from next_cursor for more with the same arguments.',
      klass: Plugent::Assistant::Tools::GetProductDetails
    },
    {
      name: 'search_shop_knowledge',
      description: 'Search active public shop policies, FAQs, opening hours, showroom addresses, and published offers.',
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

  AGENTIC = {
    'search_catalogue' => {
      klass: Plugent::Assistant::Tools::AgenticSearch,
      description: 'Search terms or SKU. Initial product search uses the first 120 characters. Omit query to compare the entire published catalogue. Use attributes for public item labels ' \
                   '(equals by default, contains or excludes substring, missing values never match). Use variant_options on one option. ' \
                   'Price sort compares eligible fixed prices. Sorted hints are for discovery only, verify details. Keep query, sort and filters with next_offset as offset. Check filters_relaxed.'
    },
    'search_shop_knowledge' => {
      klass: Plugent::Assistant::Tools::AgenticKnowledge,
      description: 'Search published policies, offers and FAQs. Initial policy search uses the first 160 characters. Without item_id only shop rules apply. ' \
                   'Use item_id and known variant_id for scoped terms. Keep query and scope with next_offset as offset. ' \
                   'For long text use entry offset and next_body_offset as body_offset with the same scope and query.'
    },
    'list_catalogue_overview' => {
      description: 'Page published categories and detail keys with next_page as page. variant_fields are filterable axes. Read items for actual combinations.'
    },
    'get_product_details' => {
      klass: Plugent::Assistant::Tools::AgenticDetails,
      description: 'Read one published item by ID or SKU. Use variant_options for exact field/value pairs on one row, or variant_id. ' \
                   'Omit filters to discover options. Select fields by label or key. Repeat the same arguments with next_cursor as cursor for more.'
    },
    'get_delivery_fee' => {
      klass: Plugent::Assistant::Tools::AgenticDelivery,
      description: 'Read configured delivery rates. Copy the buyer destination exactly. Suggest a matching configured zone for confirmation if uncertain. An area or city is enough, never ask for an address.'
    },
    'calculate_quote' => {
      klass: Plugent::Assistant::Tools::AgenticQuote,
      description: 'Calculate current prices using exact item and variant IDs and buyer quantities. Copy the buyer destination. ' \
                   'A subtotal is not a final total. Resolve missing options or delivery before quoting a total.'
    }
  }.freeze

  def self.default_registry(agentic: false)
    register_all(Plugent::Assistant::Agent::ToolRegistry.new, agentic: agentic)
  end

  def self.register_all(registry, agentic: false)
    TOOL_SPECS.each do |spec|
      spec = spec.merge(AGENTIC.fetch(spec[:name], {})) if agentic
      handler = if agentic && spec[:name] == 'list_catalogue_overview'
                  spec.fetch(:klass).new(agentic: true)
                else
                  spec.fetch(:klass).new
                end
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
