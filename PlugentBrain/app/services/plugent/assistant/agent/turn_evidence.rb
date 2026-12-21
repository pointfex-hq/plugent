# frozen_string_literal: true

# One instance per authorized turn. Each handle selects exactly one field at one
# revision. The provider can copy a claim descriptor, but cannot supply its value.
class Plugent::Assistant::Agent::TurnEvidence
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
    pending_sku = Plugent::Assistant::Agent::PendingSubject.for_follow_up(question, session_state)
    @requested_skus = [pending_sku] if @requested_skus.empty? && pending_sku
    @variant_matcher = Plugent::Assistant::Agent::VariantMatcher.new(@question, session_state: session_state)
    @displayed_choice = Plugent::Assistant::Agent::DisplayedChoice.new(@question, session_state)
    if @requested_skus.empty? && !@displayed_choice.requested? && Plugent::Assistant::Agent::PendingSubject.follow_up?(question)
      @follow_up_item = session_state.to_h.deep_stringify_keys.dig('selected_item', 'id')
    end
    @recommender = Plugent::Assistant::Agent::RecommendationEvaluator.new(@question, language: @language, session_state: session_state)
    @quote_request = Plugent::Assistant::Agent::QuoteRequest.new(@question, session_state)
    @facts = {}
    @revisions = {}
    @policies = Plugent::Assistant::Agent::KnowledgeEvidence.new
    @observed = { items: {}, variants: {}, candidates: [] }
    @fact_observed = {}
    @fact_dependencies = {}
  end

  def observed_records = @observed.transform_values(&:dup)
  def observed_for(facts) = Plugent::Assistant::Agent::QuoteReply.merge_observed(observed_records, facts, @fact_observed)
  def evidence_dependencies_for(facts) = Plugent::Assistant::Agent::QuoteReply.merge_dependencies(facts, @fact_dependencies)

  def recoverable_quote
    refs = @fact_observed.keys.select { |ref| resolve_ref(ref) && @quote_request.explicit?(@fact_observed[ref]) }
    refs.first if refs.one?
  end

  def selectable? = @facts.any?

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
    facts = Plugent::Assistant::Agent::PublicAttributes.facts(item, label, @language, @recommender) do |kind, text|
      fact(kind, text, [source(item, 'catalogue_item', label, kind == 'material_match' ? 'material' : kind)])
    end
    facts.concat(item_values(item, item, label)) if !item[:variant_query_applied] && @variant_matcher.allow_item_values?(item, variants)
    (facts + variant_facts(item, variants) + [comparison_fact(item, label)]).compact
  end

  def record_search_candidates(tool, payload)
    return unless tool == 'search_catalogue'

    rows = payload[:data].is_a?(Hash) ? payload[:data][:items] : payload[:data]
    Array(rows).first(3).each do |entry|
      @observed[:candidates] << entry.slice(:id, :name, :sku) if entry.is_a?(Hash) && entry[:id].is_a?(Integer) && entry[:name].present?
    end
  end

  def eligible_product?(payload, item)
    payload.dig(:data, :found) && item && @displayed_choice.allows?(item[:id]) && matching_source(payload, item, 'catalogue_item') &&
      (@follow_up_item.nil? || @follow_up_item == item[:id]) &&
      (@requested_skus.empty? || @requested_skus.include?(item[:sku].to_s.downcase))
  end

  def variant_facts(item, variants)
    matched = variants.select { |variant| variant_belongs?(variant, item) && @variant_matcher.match_variant?(variant, item, variants) }
    return mark_variant_ambiguous if Plugent::Assistant::Agent::EvidencePayloadBudget.ambiguous_variants?(item, matched)

    matched.flat_map do |variant|
      display = @variant_matcher.display_options(variant[:options])
      @observed[:variants][variant[:id]] = { id: variant[:id], item_id: item[:id], options: display }
      item_values(item, variant, Templates.item_label(item.stringify_keys, display, @language))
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
    if meta[:cart]&.one? && meta[:variants].one?
      variant = meta[:variants].values.first
      return [] unless @variant_matcher.matches_saved_options?(variant[:options])
    end

    text = reply.summary(payload.fetch(:data), meta, @language)
    entry = fact('order_quote', text, payload.fetch(:sources)) if text
    return [] unless entry

    ref = entry.claim.fetch('ref')
    @fact_observed[ref] = meta
    @fact_dependencies[ref] = Plugent::Assistant::Agent::QuoteReply.delivery_dependencies_for_quote(payload)
    if payload[:internal_meta]&.key?(:offer)
      @fact_dependencies[ref] << { 'kind' => 'cart_offer', 'subtotal' => payload.dig(:data, :subtotal_bdt),
                                   'id' => payload.dig(:internal_meta, :offer), 'unresolved' => payload.dig(:data, :offer_unresolved) }
    end
    [entry]
  end

  def policy_facts(payload)
    @policies.observe(payload.fetch(:data)) do |entry|
      Plugent::Assistant::Agent::QuoteReply.policy_fact_entry(payload, entry, @language) { |k, t, s| fact(k, t, s) }
    end
  end

  def localized(values) = values.fetch({ 'en' => 0, 'banglish' => 1 }.fetch(@language, 2))
end
