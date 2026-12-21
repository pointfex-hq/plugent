# frozen_string_literal: true

class Plugent::Assistant::OfflineResponder
  OUTAGE_REASONS = %w[
    provider_paused provider_unconfigured provider_unavailable provider_timeout
    provider_quota provider_rate_limited provider_circuit_open provider_auth_failed
  ].freeze
  AVAILABILITY_TEMPLATES = {
    %w[in_stock bn] => '%<label>s বর্তমানে স্টকে আছে।',
    %w[in_stock banglish] => '%<label>s ekhon stock-e ache.',
    %w[in_stock en] => '%<label>s is currently in stock.',
    %w[out_of_stock bn] => '%<label>s বর্তমানে স্টকে নেই।',
    %w[out_of_stock banglish] => '%<label>s ekhon stock-e nei.',
    %w[out_of_stock en] => '%<label>s is currently out of stock.',
    %w[unknown bn] => '%<label>s-এর স্টক নিশ্চিত করতে দোকানের মালিকের সাথে যাচাই করতে হবে।',
    %w[unknown banglish] => '%<label>s-er stock confirm korte owner-er sathe check korte hobe.',
    %w[unknown en] => 'Availability for %<label>s needs confirmation from the shop owner.'
  }.freeze

  def initialize(product_tool: Plugent::Assistant::Tools::GetProductDetails.new,
                 delivery_tool: Plugent::Assistant::Tools::GetDeliveryFee.new,
                 knowledge_tool: Plugent::Assistant::Tools::SearchShopKnowledge.new)
    @product_tool = product_tool
    @delivery_tool = delivery_tool
    @knowledge_tool = knowledge_tool
  end

  def call(context:, message:, language:, session_state: nil)
    language = 'bn' if language == 'mixed'
    parsed = Plugent::Assistant::OfflinePatterns.match(message)
    return unless parsed

    case parsed[:intent]
    when :price then answer_price(context, parsed, language, session_state)
    when :availability then answer_availability(context, parsed, language, session_state)
    when :delivery_fee then answer_delivery_fee(context, parsed[:location], language, session_state)
    end
  end

  private

  def answer_price(context, parsed, language, session_state)
    lookup = resolve_product_target(context, parsed, session_state)
    return unless lookup

    price = lookup[:price_bdt]
    return unless lookup[:price_mode] == 'fixed' && price.present?

    reply = format_price(lookup[:label], price, language)
    build_answer(reply, language, lookup[:sources], lookup[:observed])
  end

  def answer_availability(context, parsed, language, session_state)
    lookup = resolve_product_target(context, parsed, session_state)
    return unless lookup

    reply = format_availability(lookup[:label], lookup[:stock_state], language)
    build_answer(reply, language, lookup[:sources], lookup[:observed])
  end

  def answer_delivery_fee(context, location, language, session_state = nil)
    item_id = selected_item_id(session_state)
    response = @delivery_tool.call(arguments: { 'location' => location, 'item_id' => item_id }.compact, context: context)
    data = response[:data]
    return unless response[:ok] && data[:configured] && !data[:needs_location] && !data[:policy_qualified] && data[:fee_bdt].present?
    return if conditional_delivery_policy?(context, item_id)

    reply = format_delivery(location, data[:fee_bdt], language)
    deps = [{ 'kind' => 'delivery_policy_absent', 'item_ids' => Array(item_id) }]
    build_answer(reply, language, Array(response[:sources]), nil).merge(evidence_dependencies: deps)
  end

  def conditional_delivery_policy?(context, item_id = nil)
    result = @knowledge_tool.call(arguments: { 'query' => 'delivery' }, context: context)
    return true unless result[:ok] && result.dig(:data, :entries).is_a?(Array)
    return true if result.dig(:data, :ambiguous)

    entries = result.dig(:data, :entries)
    return entries.any? unless item_id

    entries.any? { |entry| entry[:catalogue_item_id].nil? || entry[:catalogue_item_id] == item_id }
  end

  def resolve_product_target(context, parsed, session_state)
    return lookup_by_sku(context, parsed[:sku]) if parsed[:sku].present?

    pending = Plugent::Assistant::Agent::PendingSubject.sanitize(session_state.to_h['pending_subject'])
    return lookup_by_sku(context, pending.fetch('sku')) if parsed[:use_selected] && pending

    lookup_by_selection(context, session_state)
  end

  def lookup_by_sku(context, sku)
    response = @product_tool.call(arguments: { 'sku' => sku }, context: context)
    item = response.dig(:data, :item)
    return unless response[:ok] && response.dig(:data, :found) && item
    return if requires_variant_selection?(item)

    product_payload(item, nil, response[:sources])
  end

  def lookup_by_selection(context, session_state)
    item_id = selected_item_id(session_state)
    return unless item_id

    response = @product_tool.call(arguments: { 'item_id' => item_id }, context: context)
    item = response[:ok] && response.dig(:data, :found) ? response.dig(:data, :item) : nil
    return unless item

    resolve_selected_variant(item, session_state['selected_variant'], response[:sources])
  end

  def selected_item_id(session_state)
    return unless session_state.is_a?(Hash)

    id = session_state.dig('selected_variant', 'item_id') || session_state.dig('selected_item', 'id')
    id if id.is_a?(Integer) && id.positive?
  end

  def resolve_selected_variant(item, sel_var, sources)
    if sel_var.is_a?(Hash) && sel_var['id'].is_a?(Integer)
      variant = Array(item[:variants]).find { |v| v[:id] == sel_var['id'] }
      return unless variant

      label = variant_label(variant) || item[:name]
      var_source = { id: variant[:id], kind: 'variant', label: label, revision: variant[:revision], fields_used: %w[price stock] }
      return product_payload(item, variant, Array(sources) + [var_source])
    end

    return if requires_variant_selection?(item)

    product_payload(item, nil, sources)
  end

  def requires_variant_selection?(item)
    item[:variants_truncated] || item[:total_variants].to_i.positive? || Array(item[:variants]).any?
  end

  def product_payload(item, variant, sources)
    label = variant ? "#{item[:name]} (#{variant_label(variant)})" : item[:name]
    price_bdt = variant ? variant[:effective_price_bdt] : item[:price_bdt]
    stock_state = variant ? variant[:stock_state] : item[:stock_state]
    {
      label: label, price_mode: item[:price_mode], price_bdt: price_bdt,
      stock_state: stock_state, sources: Array(sources),
      observed: observed_selection(item, variant)
    }
  end

  def observed_selection(item, variant)
    variants = variant ? { variant[:id] => { id: variant[:id], item_id: item[:id], options: variant[:options] } } : {}
    { items: { item[:id] => item.slice(:id, :name, :sku) }, variants: variants }
  end

  def variant_label(variant)
    values = variant[:options].is_a?(Hash) ? variant[:options].values.compact : []
    values.join(' / ').presence
  end

  def format_price(label, price, language)
    case language
    when 'bn' then "#{label}-এর দাম ৳#{price}।"
    when 'banglish' then "#{label}-er dam ৳#{price}."
    else "#{label} is ৳#{price}."
    end
  end

  def format_availability(label, stock_state, language)
    language = 'bn' if language == 'mixed'
    template = AVAILABILITY_TEMPLATES.fetch([stock_state, language], AVAILABILITY_TEMPLATES.fetch(%w[unknown en]))
    format(template, label: label)
  end

  def format_delivery(location, fee, language)
    case language
    when 'bn' then "#{location}-এ ডেলিভারি চার্জ ৳#{fee}।"
    when 'banglish' then "#{location}-e delivery charge ৳#{fee}."
    else "Delivery fee for #{location} is ৳#{fee}."
    end
  end

  def build_answer(reply_text, language, sources, observed)
    {
      outcome: 'answer',
      reason_code: 'offline_verified_answer',
      language: language,
      reply_text: reply_text,
      sources: sources.uniq,
      handoff: nil,
      observed: observed
    }
  end
end
