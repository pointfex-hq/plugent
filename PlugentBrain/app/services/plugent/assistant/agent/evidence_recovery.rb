# frozen_string_literal: true

# Recover only tightly scoped buyer requests. Never parse provider prose as tool arguments.
class Plugent::Assistant::Agent::EvidenceRecovery
  MATERIAL = /\A(?:(?:ওটার|এটার|এর)\s+)?(?:কাপড়|কাপড়|ফ্যাব্রিক)\s+(?:কী|কি)\??\z/
  CORRECTION = /\A(?:na|no|actually|instead|না) (xs|s|m|l|xl|xxl) ([a-z]+) e (?:kal|tomorrow) (?:pabo|hobe)\??\z/
  SUBTOTAL = /\A([1-9]\d?)\s*(?:টা|টি) ([\p{L}\p{M} ]{1,80}) ডেলিভারিসহ কত\??(?: [\p{L}\p{M} ]+ আছে\??)?\z/

  SIZE_PRICE = /\A([\p{L}\p{M} ]{2,80}) (?:xs|s|m|l|xl|xxl) (?:er dam|price|দাম)\??\z/
  SKU_PRICE = /\A(?:what is the )?price of ([a-z0-9_-]+)\??\z/

  def self.detail_reply(response, turn, messages, &)
    return unless response.tool_calls.one?

    reader = new(turn[:message], turn[:session_state])
    ref = case messages.last.name
          when 'get_product_details' then reader.detail_ref(messages, response.tool_calls.first.arguments)
          when 'search_catalogue' then reader.sku_ref(&)
          end
    response.with(content: "GROUNDED: #{ref}", finish_reason: 'stop', tool_calls: []) if ref
  end

  def self.read(name, arguments)
    call = Plugent::Assistant::ProviderContract::ToolCall.new('local', name, arguments, arguments.to_json, false)
    messages = []
    return {} if yield([call], messages)

    JSON.parse(messages.last.content)
  end

  def self.apply(response, turn, &)
    return response unless turn[:trace].tool_calls.zero? && response.finish_reason == 'stop'

    plan = new(turn[:message], turn[:session_state]).plan { |name, args| read(name, args, &) }
    plan ? response.with(content: plan) : response
  end

  # A clarification is premature if a single published item already answers the question.
  def clarification_ref(&)
    route = Plugent::Assistant::Router.new.call(@text, context: { item_id: @item })
    kind = { 'price' => 'price', 'stock' => 'availability' }[route[:intent]]
    return unless kind && route[:variant_options] == {}

    codes = @text.scan(Plugent::Assistant::Router::SKU).uniq
    args = if codes.one? && route[:query] == codes.first
             { 'sku' => codes.first }
           elsif codes.empty? && @item.is_a?(Integer) && route[:item_id] == @item
             { 'item_id' => @item }
           end
    return unless args

    payload = self.class.read('get_product_details', args, &)
    item = payload.dig('data', 'item')
    return unless item && item['total_variants'] == 0
    return unless args['sku'] ? item['sku'].to_s.downcase == args['sku'] : item['id'] == @item

    claim = unique_claim(payload, kind)
    claim['ref'] if claim && claim['id'] == item['id'] && claim['revision'] == item['revision']
  end

  def sku_ref(&)
    sku = SKU_PRICE.match(@text)
    return unless sku && sku[1].match?(/[0-9]/)

    arguments = { 'sku' => sku[1] }
    payload = self.class.read('get_product_details', arguments, &)
    item = payload.dig('data', 'item')
    return unless item && exact_sku?(item, arguments)

    unique_claim(payload, 'price')&.fetch('ref')
  end

  def initialize(message, state)
    @quantity = state.to_h['quantity']
    @text = message.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0123456789').strip.squish
    @item = state.to_h.dig('selected_item', 'id')
  end

  def detail_ref(messages, arguments)
    payload = JSON.parse(messages.last.content)
    item = payload.dig('data', 'item')
    return unless item

    return unique_claim(payload, 'material')&.fetch('ref') if item['id'] == @item && MATERIAL.match?(@text)

    price_ref(payload, item, messages, arguments)
  end

  def price_ref(payload, item, messages, arguments)
    price = unique_claim(payload, 'price')
    return unless price

    return price['ref'] if exact_sku?(item, arguments) && price['item_id'].nil?

    price['ref'] if price['item_id'] == item['id'] && unique_variant?(messages, item)
  end

  def exact_sku?(item, arguments)
    return unless item['total_variants']&.zero?

    sku = SKU_PRICE.match(@text)
    sku && arguments['sku'].to_s.downcase == sku[1] && item['sku'].to_s.downcase == sku[1]
  end

  def unique_variant?(messages, item)
    return if item['variants_truncated'] || item['variant_ambiguous']

    match = SIZE_PRICE.match(@text)
    return unless match && messages[-3]&.name == 'search_catalogue'
    return unless "#{item['name'].downcase} ".start_with?("#{match[1]} ")

    data = JSON.parse(messages[-3].content)['data'].to_h
    unique_item?(data, item)
  end

  def unique_item?(data, item)
    data['coverage_complete'] && data['total_matches'] == 1 && data.dig('items', 0, 'id') == item['id']
  end

  def plan(&read)
    @read = read
    return subtotal(SUBTOTAL.match(@text)) if SUBTOTAL.match?(@text)
    return unless @item.is_a?(Integer) && @item.positive?

    if MATERIAL.match?(@text)
      claim = unique_claim(@read.call('get_product_details', { 'item_id' => @item }), 'material')
      return "GROUNDED: #{claim['ref']}" if claim
    end
    match = CORRECTION.match(@text)
    correction(*match.captures) if match
  end

  private

  def subtotal(match)
    count, name = match.captures
    data = @read.call('search_catalogue', { 'query' => name })['data']
    return unless data && data['coverage_complete'] && data['total_matches'] == 1

    item = data['items'].first
    return unless item && item['name'].to_s.unicode_normalize(:nfkc).downcase == name

    quote({ 'item_id' => item['id'], 'quantity' => count.to_i })
  end

  def correction(size, area)
    fees = Plugent::Assistant::Tools::GetDeliveryFee
    return unless (fees::INSIDE_AREAS + fees::OUTSIDE_AREAS).include?(area)

    details = @read.call('get_product_details', { 'item_id' => @item, 'variant_query' => size.upcase })
    price = unique_claim(details, 'price')
    return unless price && price['item_id'] == @item

    quote({ 'item_id' => @item, 'variant_id' => price['id'], 'quantity' => @quantity || 1 }, area)
  end

  def quote(line, area = nil)
    result = @read.call('calculate_quote', { 'lines' => [line], 'location' => area }.compact)
    claim = unique_claim(result, 'order_quote')
    return unless claim

    area ? "SUMMARY: #{claim['ref']} | delivery_eta" : "GROUNDED: #{claim['ref']}"
  end

  def unique_claim(payload, kind)
    claims = Array(payload['claims']).select { |claim| claim['kind'] == kind }
    claims.first if claims.one?
  end
end
