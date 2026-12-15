# frozen_string_literal: true

# Recover only tightly scoped buyer requests. Never parse provider prose as tool arguments.
class Plugent::Assistant::Agent::EvidenceRecovery
  MATERIAL = /\A(?:(?:ওটার|এটার|এর)\s+)?(?:কাপড়|কাপড়|ফ্যাব্রিক)\s+(?:কী|কি)\??\z/
  CORRECTION = /\A(?:na|no|actually|instead|না) (xs|s|m|l|xl|xxl) ([a-z]+) e (?:kal|tomorrow) (?:pabo|hobe)\??\z/
  SUBTOTAL = /\A([1-9]\d?)\s*(?:টা|টি) ([\p{L}\p{M} ]{1,80}) ডেলিভারিসহ কত\??(?: [\p{L}\p{M} ]+ আছে\??)?\z/

  def self.apply(response, turn)
    return response unless turn[:trace].tool_calls.zero? && response.finish_reason == 'stop'

    plan = new(turn[:message], turn[:session_state]).plan do |name, arguments|
      call = Plugent::Assistant::ProviderContract::ToolCall.new('local', name, arguments, arguments.to_json, false)
      messages = []
      break if yield([call], messages)

      JSON.parse(messages.last.content)
    end
    plan ? response.with(content: plan) : response
  end

  def initialize(message, state)
    @quantity = state.to_h['quantity']
    @text = message.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0123456789').strip.squish
    @item = state.to_h.dig('selected_item', 'id')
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
