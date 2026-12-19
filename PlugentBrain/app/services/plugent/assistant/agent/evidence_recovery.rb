# frozen_string_literal: true

# Recover only tightly scoped buyer requests. Never parse provider prose as tool arguments.
class Plugent::Assistant::Agent::EvidenceRecovery
  def self.read(name, arguments)
    call = Plugent::Assistant::ProviderContract::ToolCall.new('local', name, arguments, arguments.to_json, false)
    messages = []
    return {} if yield([call], messages)

    JSON.parse(messages.last.content)
  end

  # A clarification is premature if a single published item already answers the question.
  def clarification_ref(&)
    args = requested_identity
    return unless args && simple_lookup?

    verified_ref(self.class.read('get_product_details', args, &), args)
  end

  # Search results are candidates only. Resolve the buyer's identifier against
  # the published detail tool, never an identifier parsed from generated text.
  def search_identity(message)
    result = JSON.parse(message.content)
    return unless result['ok']

    data = result['data']
    args = requested_identity
    if !args && data.is_a?(Hash) && @codes.empty?
      rows = Array(data['items'])
      return unless data['coverage_complete'] && !data['truncated'] && data['total_matches'] == rows.size

      matches = rows.select { |row| named?(row) }
      args = { 'item_id' => matches.first['id'] } if matches.one?
    end
    args if simple_lookup?
  end

  def requested_identity
    return { 'sku' => @codes.first } if @codes.one?
    return unless @codes.empty? && @item.is_a?(Integer) && @route[:item_id] == @item

    { 'item_id' => @item }
  end

  def named?(item)
    item.values_at('name', 'sku').compact.any? do |value|
      name = value.unicode_normalize(:nfkc).downcase.squish
      name.present? && @text.match?(/(?<![\p{L}\p{N}-])#{Regexp.escape(name)}(?![\p{L}\p{N}-])/)
    end
  end

  def simple_lookup?
    %w[price stock lookup].include?(@route[:intent]) && @route[:variant_options].blank? && @codes.size <= 1
  end

  def requested_kind
    router = Plugent::Assistant::Router
    case @route[:intent]
    when 'price' then 'price' if router::PRICE.match?(@text)
    when 'stock' then 'availability' if router::STOCK.match?(@text)
    end
  end

  def verified_ref(payload, args)
    item = payload.dig('data', 'item')
    return unless payload['ok'] && item && item['total_variants'] == 0 && simple_lookup?
    return unless args['sku'] ? item['sku'].to_s.downcase == args['sku'] : item['id'] == args['item_id']

    # Field titles come from this shop. Ambiguous labels require model selection.
    question = item.values_at('name', 'sku').compact_blank.reduce(@text) { |text, value| text.gsub(value.downcase, ' ') }
    tokens = question.scan(/[\p{L}\p{M}\p{N}]+/)
    fields = item['field_labels'].to_h.select do |_, label|
      words = label.unicode_normalize(:nfkc).downcase.scan(/[\p{L}\p{M}\p{N}]+/)
      (words & tokens).any? { |word| word.size >= 3 }
    end
    return if fields.size > 1 || (fields.any? && requested_kind)

    kind = fields.keys.first || requested_kind
    claim = unique_claim(payload, kind) if kind
    claim['ref'] if claim && claim['id'] == item['id'] && claim['revision'] == item['revision']
  end

  def initialize(message, state)
    @text = message.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0123456789').strip.squish
    @item = state.to_h.dig('selected_item', 'id')
    @codes = Plugent::Assistant::Agent::VariantMatcher.extract_skus(@text)
    @route = Plugent::Assistant::Router.new.call(@text, context: { item_id: @item })
    # A bare follow-up can refer to an accepted selection even without a pronoun.
    follow_up = Plugent::Assistant::OfflinePatterns.match(@text)
    @route = @route.merge(item_id: @item) if follow_up&.dig(:use_selected) && @codes.empty?
  end

  def detail_ref(message)
    payload = JSON.parse(message.content)
    item = payload.dig('data', 'item')
    return unless item

    identity = requested_identity
    identity ||= { 'item_id' => item['id'] } if @codes.empty? && named?(item)
    verified_ref(payload, identity) if identity
  end

  def unique_claim(payload, kind)
    claims = Array(payload['claims']).select { |claim| claim['kind'] == kind }
    claims.first if claims.one?
  end
end
