# frozen_string_literal: true

# One instance per authorized turn. Each handle selects exactly one field at one
# revision. The provider can copy a claim descriptor, but cannot supply its value.
class Plugent::Assistant::Agent::TurnEvidence
  Vocabulary = Plugent::Assistant::Agent::PublishedVocabulary
  Templates = Plugent::Assistant::ReplyTemplates
  Fact = Data.define(:claim, :text, :sources)
  STOCK = {
    'in_stock' => ['available', 'stock-e ache', 'স্টকে আছে'],
    'out_of_stock' => ['out of stock', 'stock-e nei', 'স্টকে নেই'],
    'unknown' => ['availability unknown', 'stock confirm kora jayni', 'স্টক নিশ্চিত নয়']
  }.freeze

  def initialize(account_id:, language:, question:, session_state: nil)
    @account_id = account_id
    @language = language
    @question = question.unicode_normalize(:nfkc).downcase
    @requested_skus = Plugent::Assistant::Agent::VariantMatcher.extract_skus(@question)
    @variant_matcher = Plugent::Assistant::Agent::VariantMatcher.new(@question, session_state: session_state)
    @recommender = Plugent::Assistant::Agent::RecommendationEvaluator.new(@question, language: @language)
    @quote_request = Plugent::Assistant::Agent::QuoteRequest.new(@question, session_state)
    @facts = {}
    @revisions = {}
    @policies = Plugent::Assistant::Agent::KnowledgeEvidence.new
    @observed = { items: {}, variants: {}, candidates: [] }
    @fact_observed = {}
    @proposals = {}
    @fact_dependencies = {}
    @simple_items = Set.new
    @asked_fields = {}
    @selected_id = session_state.to_h.deep_stringify_keys.dig('selected_item', 'id')
  end

  def observed_records = @observed.transform_values(&:dup)
  def observed_for(facts) = Plugent::Assistant::Agent::QuoteReply.merge_observed(observed_records, facts, @fact_observed)
  def evidence_dependencies_for(facts) = Plugent::Assistant::Agent::QuoteReply.merge_dependencies(facts, @fact_dependencies)

  def proposal_for(facts)
    quote = facts.find { |fact| fact.claim['kind'] == 'order_quote' }
    return unless quote

    ref = quote.claim['ref']
    @proposals[ref] if resolve_ref(ref)
  end

  def recoverable_quote
    refs = @fact_observed.keys.select { |ref| resolve_ref(ref) && @quote_request.explicit?(@fact_observed[ref]) }
    refs.first if refs.one?
  end

  def selectable? = @facts.any?

  def independent_item_fields?(facts)
    return false if @requested_skus.many? || @variant_clarification_required

    ids = facts.map { |fact| fact.claim['id'] }.uniq
    return false unless ids.one? && @simple_items.include?(ids.first)
    item = @observed[:items].fetch(ids.first)
    if @requested_skus.one?
      return false unless item[:sku].to_s.downcase == @requested_skus.first
    else
      name = Vocabulary.normalize(item[:name])
      return false unless @observed[:items].one? && (@selected_id == ids.first || (name.present? && @question.match?(Vocabulary.boundary(name))))
    end

    facts.all? do |fact|
      fact.sources.one? && fact.sources.first[:kind] == 'catalogue_item' && !fact.claim['kind'].in?(%w[recommendation material_match price_comparison])
    end
  end

  # Check explicit seller-defined labels independently of the writer. Never
  # infer an option, add a different product or use a discarded claim.
  def requested_keys(facts, gaps)
    return [] unless independent_item_fields?(facts)

    labels = @asked_fields.fetch(facts.first.claim['id'], {})
    Vocabulary.requested_fields(@question, labels) - Vocabulary.requested_fields(gaps.join(' '), labels)
  end

  def omitted_fields(facts, gaps: [])
    return [] unless independent_item_fields?(facts)

    id = facts.first.claim['id']
    missing = requested_keys(facts, gaps) - facts.map { |fact| fact.claim['kind'] }
    @facts.filter_map do |ref, fact|
      resolve_ref(ref) if fact.claim['id'] == id && missing.include?(fact.claim['kind'])
    end
  end

  def budget_unclear? = @recommender.budget_unclear?

  def knowledge_unclear? = @policies.ambiguous?

  def attach(tool, payload, account_id:, byte_limit:)
    return payload unless authorized_payload?(payload, account_id)

    @variant_clarification_required = false
    record_search_candidates(tool, payload)
    candidates = candidates_for(tool, payload)
    if tool == 'calculate_quote' && candidates.empty?
      return { ok: false, error: 'quote_mismatch', message: 'Recheck buyer items, options, quantities and destination or ask for clarification.' }
    end
    return payload if candidates.empty? && !@variant_clarification_required

    store_candidates(payload, candidates, byte_limit)
  end

  def resolve(claim)
    fact = resolve_ref(claim['ref']) if claim.is_a?(Hash)
    fact if fact&.claim.eql?(claim)
  end

  def resolve_ref(ref)
    fact = @facts[ref] if ref.is_a?(String)
    fact if fact && current_read?(fact) && !(fact.claim['kind'] == 'policy' && !@policies.admissible?(fact.claim['id']))
  end

  private

  def store_candidates(payload, candidates, byte_limit)
    flags = { budget_clarification_required: candidates.any? && @recommender.budget_unclear?,
              variant_clarification_required: @variant_clarification_required }
    clean = payload.except(:internal_meta, 'internal_meta')
    enriched, kept = Plugent::Assistant::Agent::EvidencePayloadBudget.fit(payload: clean, candidates: candidates,
                                                                          byte_limit: byte_limit, flags: flags)
    kept.each { |fact| remember(fact) }
    enriched
  end

  def authorized_payload?(payload, account_id)
    account_id == @account_id && payload.is_a?(Hash) && payload[:ok] == true &&
      [payload[:account_id], *Array(payload[:sources]).filter_map { |src| src[:account_id] if src.is_a?(Hash) }].compact.all?(@account_id)
  end

  def remember(fact)
    @facts[fact.claim.fetch('ref')] = fact
    fact.sources.each { |record| @revisions[record.values_at(:kind, :id)] = record[:revision] }
  end

  def current_read?(fact) = fact.sources.all? { |record| @revisions[record.values_at(:kind, :id)] == record[:revision] }

  def candidates_for(tool, payload)
    { 'get_product_details' => -> { product_facts(payload) }, 'get_delivery_fee' => -> { fee_facts(payload) },
      'search_shop_knowledge' => -> { policy_facts(payload) }, 'calculate_quote' => -> { quote_facts(payload) } }.fetch(tool, -> { [] }).call
  end

  def source(record, kind, label, field)
    return unless record[:id].is_a?(Integer) && record[:revision].is_a?(Integer) && label.is_a?(String) && label.present?

    { kind: kind, id: record[:id], revision: record[:revision], label: label, fields_used: [field] }
  end

  def fact(kind, text, sources)
    return if sources.any?(&:nil?)

    record = sources.last
    ref = Plugent::Assistant::Agent::EvidencePayloadBudget.build_ref(kind, sources)
    descriptor = { 'kind' => kind, 'id' => record[:id], 'revision' => record[:revision], 'ref' => ref }
    if record[:kind] == 'variant'
      descriptor['item_id'] = sources.first[:id]
      descriptor['item_revision'] = sources.first[:revision]
    end
    Fact.new(descriptor, text, sources)
  end

  def product_facts(payload)
    item = payload.dig(:data, :item)
    return [] unless eligible_product?(payload, item)

    @observed[:items][item[:id]] = item.slice(:id, :name, :sku)
    label = Templates.name(item.stringify_keys, @language)
    variants = Array(item[:variants])
    @simple_items.delete(item[:id])
    published = item.fetch(:custom_fields, {}).to_h.keys & Plugent::CatalogueFields::PUBLIC_CUSTOM_FIELDS
    @asked_fields[item[:id]] = published.index_with(&:humanize).merge(item.fetch(:field_labels, {}))
    constraints = Vocabulary.options(@question, variants)
    all_variants = variants
    variants = variants.select { |variant| Vocabulary.satisfies?(variant[:options], constraints) } if constraints.any?
    @simple_items.add(item[:id]) if variants.empty? && item[:total_variants] == 0 && !item[:variants_truncated] &&
                                      item[:fields_complete] != false && item[:description_complete] != false && !item[:partial_read]
    facts = Plugent::Assistant::Agent::PublicAttributes.facts(item, label, @language, @recommender) do |kind, text|
      fact(kind, text, [source(item, 'catalogue_item', label, kind == 'material_match' ? 'material' : kind)])
    end
    base_allowed = constraints.empty? && !item[:variant_query_applied] && !item[:variants_truncated]
    facts.concat(item_values(item, item, label)) if base_allowed && @variant_matcher.allow_item_values?(item, variants)
    comparison = comparison_fact(item, label) if base_allowed
    (facts + variant_facts(item, variants, all_variants) + [comparison]).compact
  end

  def record_search_candidates(tool, payload)
    return unless tool == 'search_catalogue'

    rows = payload[:data].is_a?(Hash) ? payload[:data][:items] : payload[:data]
    Array(rows).first(3).each do |entry|
      @observed[:candidates] << entry.slice(:id, :name, :sku) if entry.is_a?(Hash) && entry[:id].is_a?(Integer) && entry[:name].present?
    end
  end

  def eligible_product?(payload, item)
    payload.dig(:data, :found) && item && matching_source(payload, item, 'catalogue_item') &&
      (@requested_skus.empty? || @requested_skus.include?(item[:sku].to_s.downcase))
  end

  def variant_facts(item, variants, all_variants)
    matched = variants.select { |variant| variant_belongs?(variant, item) && @variant_matcher.match_variant?(variant, item, all_variants) }
    return mark_variant_ambiguous if Plugent::Assistant::Agent::EvidencePayloadBudget.ambiguous_variants?(item, matched)

    matched.flat_map do |variant|
      display = @variant_matcher.display_options(variant[:options])
      @observed[:variants][variant[:id]] = { id: variant[:id], item_id: item[:id], options: display }
      labels = item.fetch(:option_labels, {})
      visible = display.each_with_index.to_h do |(key, value), index|
        title = labels[key].presence || (key.start_with?('f_') ? "Option #{index + 1}" : key)
        [title, value]
      end
      next [] if visible.size != display.size
      item_values(item, variant, Templates.item_label(item.stringify_keys, visible, @language))
    end
  end

  def mark_variant_ambiguous
    @variant_clarification_required = true
    []
  end

  def variant_belongs?(variant, item) = variant[:catalogue_item_id].nil? || variant[:catalogue_item_id] == item[:id]

  def item_values(item, record, label)
    variant = !item.equal?(record)
    kind = variant ? 'variant' : 'catalogue_item'
    parent = variant ? [source(item, 'catalogue_item', item[:name], 'name')] : []
    state = STOCK[record[:stock_state]]
    availability = fact('availability', "#{label} — #{localized(state)}", parent + [source(record, kind, label, 'stock_state')]) if state
    [availability, price_fact(item, record, label, kind), recommendation_fact(item, record, label, kind)].compact
  end

  def recommendation_fact(item, record, label, kind)
    return unless @recommender.eligible_fit?(item, record)

    sources = kind == 'variant' ? [parent_price_source(item, record)] : []
    sources << source(item, 'catalogue_item', item[:name], 'material') if item.dig(:custom_fields, 'material').present?
    sources.push(source(record, kind, label, 'price_bdt'), source(record, kind, label, 'stock_state'))
    fact('recommendation', @recommender.fit_text(item, record, label), sources)
  end

  def comparison_fact(item, label)
    sources = [source(item, 'catalogue_item', label, 'price_bdt'), source(item, 'catalogue_item', label, 'stock_state')]
    sources << source(item, 'catalogue_item', label, 'material') if item.dig(:custom_fields, 'material').present?
    @recommender.record_comparison(item, label, sources)
    text, all_sources = @recommender.comparison_payload
    fact('price_comparison', text, all_sources) if text
  end

  def price_fact(item, record, label, kind)
    variant = kind == 'variant'
    price = variant ? record[:effective_price_bdt] : record[:price_bdt]
    sources = variant ? [parent_price_source(item, record)] : []
    sources << source(record, kind, label, 'price_bdt')
    return fact('price', "#{label} — ৳#{price}", sources) if Plugent::Money.valid?(price)
    return unless price.nil? && item[:price_mode] == 'quote'

    sources = [source(item, kind, label, 'price_mode')] unless variant
    fact('quote', format(Templates.words(@language).fetch(:quote), item: label), sources)
  end

  def parent_price_source(item, variant)
    fallback = item[:price_mode] == 'quote' ? 'price_mode' : 'price_bdt'
    source(item, 'catalogue_item', item[:name], variant[:price_bdt].present? ? 'name' : fallback)
  end

  def matching_source(read, rec, kind) = Array(read[:sources]).find { |s| s.values_at(:kind, :id, :revision) == [kind, rec[:id], rec[:revision]] }

  def fee_facts(payload)
    entries = Plugent::Assistant::Agent::QuoteReply.fee_facts(payload, @language) { |kind, text, sources| fact(kind, text, sources) }
    entries.each { |e| @fact_dependencies[e.claim.fetch('ref')] = Plugent::Assistant::Agent::QuoteReply.delivery_dependencies_for_fee(payload) }
    entries
  end

  def quote_facts(payload)
    reply = Plugent::Assistant::Agent::QuoteReply
    meta = reply.verified_meta(payload, account_id: @account_id)
    return [] unless @quote_request.matches?(meta)
    text = reply.summary(payload.fetch(:data), meta, @language)
    entry = fact('order_quote', text, payload.fetch(:sources)) if text
    return [] unless entry

    ref = entry.claim.fetch('ref')
    @fact_observed[ref] = meta
    @proposals[ref] = reply.proposal(payload, meta) if meta[:cart].present?
    @fact_dependencies[ref] = Plugent::Assistant::Agent::QuoteReply.delivery_dependencies_for_quote(payload)
    if payload[:internal_meta]&.key?(:offer)
      @fact_dependencies[ref] << { 'kind' => 'cart_offer', 'subtotal' => payload.dig(:data, :subtotal_bdt),
                                   'id' => payload.dig(:internal_meta, :offer), 'unresolved' => payload.dig(:data, :offer_unresolved) }
    end
    [entry]
  end

  def policy_facts(payload)
    @policies.observe(payload.fetch(:data)) do |entry|
      Plugent::Assistant::Agent::QuoteReply.policy_fact_entry(payload, entry) { |k, t, s| fact(k, t, s) }
    end
  end

  def localized(values) = values.fetch({ 'en' => 0, 'banglish' => 1 }.fetch(@language, 2))
end
