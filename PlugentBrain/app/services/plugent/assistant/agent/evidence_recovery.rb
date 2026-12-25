# frozen_string_literal: true

# Recover only tightly scoped buyer requests. Never parse provider prose as tool arguments.
class Plugent::Assistant::Agent::EvidenceRecovery
  Vocabulary = Plugent::Assistant::Agent::PublishedVocabulary

  def self.read(name, arguments)
    call = Plugent::Assistant::ProviderContract::ToolCall.new('local', name, arguments, arguments.to_json, false)
    messages = []
    return {} if yield([call], messages)

    JSON.parse(messages.last.content)
  end

  # A clarification is premature if a single published item already answers the question.
  def clarification_ref(&)
    args = requested_identity
    args ||= { 'item_id' => @item } if @codes.empty? && @item.is_a?(Integer)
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
    return unless @codes.empty? && @item.is_a?(Integer) && (@hint&.dig(:use_selected) || selected_reference?)

    { 'item_id' => @item }
  end

  def named?(item)
    item.values_at('name', 'sku').compact.any? do |value|
      name = value.unicode_normalize(:nfkc).downcase.squish
      name.present? && @text.match?(/(?<![\p{L}\p{N}-])#{Regexp.escape(name)}(?![\p{L}\p{N}-])/)
    end
  end

  def simple_lookup?
    @codes.size <= 1 && !Plugent::Assistant::OfflinePatterns::COMPOUND.match?(@text)
  end

  # Routing hints such as "hobe" and "koto" are too broad to select a fact.
  def requested_kind(question)
    intent = Plugent::Assistant::OfflinePatterns.match(@text)&.dig(:intent)
    kinds = []
    kinds << 'price' if intent == :price || question.match?(/\b(?:price|dam|daam|taka|tk)\b|দাম|মূল্য/)
    kinds << 'availability' if intent == :availability || question.match?(/\bstock\b|স্টক/)
    kinds << 'material' if question.match?(/\b(?:material|fabric|kapor|kapor-er)\b|কাপড়|কাপড়|উপাদান/)
    kinds.first if kinds.one?
  end

  # Compare full tokens and limited English word forms, never arbitrary prefixes.
  def field_tokens(text)
    text.unicode_normalize(:nfkc).downcase.scan(/[\p{L}\p{M}\p{N}]+/).filter_map do |word|
      next if word.size < 3

      word.sub(/\A([a-z]{4,}l)(?:y|e|ed|ing)\z/, '\1').sub(/\A([a-z]{4,}[^s])s\z/, '\1')
    end
  end

  def verified_ref(payload, args)
    item = payload.dig('data', 'item')
    return unless payload['ok'] && item && @codes.size <= 1
    return if payload['variant_clarification_required']
    return unless args['sku'] ? item['sku'].to_s.downcase == args['sku'] : item['id'] == args['item_id']

    # Field titles come from this shop. Ambiguous labels require model selection.
    question = item.values_at('name', 'sku').compact_blank.reduce(@text) { |text, value| text.gsub(value.downcase, ' ') }
    tokens = field_tokens(question)
    labels = item['field_labels'].to_h
    exact = Vocabulary.requested_fields(question, labels)
    fields = exact.empty? ? labels.select { |_, label| (field_tokens(label) & tokens).any? } : labels.slice(*exact)
    basic = requested_kind(question)
    return if fields.size > 1 || (fields.any? && basic)

    kind = fields.keys.first || basic
    claim = unique_claim(payload, kind) if kind
    return unless claim
    if claim.key?('item_id')
      claim['ref'] if claim.values_at('item_id', 'item_revision') == item.values_at('id', 'revision')
    elsif claim.values_at('id', 'revision') == item.values_at('id', 'revision')
      claim['ref']
    end
  end

  def initialize(message, state)
    @text = message.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0123456789').strip.squish
    @item = state.to_h.dig('selected_item', 'id')
    @codes = Plugent::Assistant::Agent::VariantMatcher.extract_skus(@text)
    # An optional exact fast path cannot choose or exclude a model tool.
    @hint = Plugent::Assistant::OfflinePatterns.match(@text)
  end

  # A pronoun can narrow a read to the accepted item. It never supplies
  # a value or selects a field on its own.
  def selected_reference?
    @text.match?(/\b(?:this|that|it|eta|oita|eita)\b|এটা|ওটা|এটির|ওটির|ওইটার/)
  end

  def prefetch_identity
    return unless simple_lookup?
    # Let the model supply variant_query before spending a detail read on a partial page.
    return if Plugent::Assistant::Agent::VariantMatcher::SIZE_PATTERN.match?(@text)
    return unless @hint || requested_kind(@text)

    requested_identity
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
