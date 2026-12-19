# frozen_string_literal: true

class Plugent::Assistant::Agent::TerminalPlan
  PROMPT = <<~TEXT
    When ready to answer without calling another tool, reply in plain text using exactly one of these formats:
    - Ordinary greeting, chat, or general knowledge (no shop tools needed): start with "DIRECT:" followed by your concise answer. Never mention shop delivery, returns, stock, prices, or offers in a DIRECT reply.
    - Verified seller facts, recommendations, or comparisons (after calling get_product_details, get_delivery_fee, or search_shop_knowledge; search_catalogue only finds candidates): start with "GROUNDED:" followed by 1 to 6 comma-separated exact ref values from tool results' claims arrays, in order. Never add other text, prices, or explanations. For a recorded material preference, pick material_match when offered. For a verified budget/need recommendation, pick recommendation when offered; for a multi-product comparison, pick price_comparison when offered.
    - Verified facts plus an unanswered delivery-date question: use "SUMMARY: price_or_quote_ref | delivery_eta" with one exact current price or order_quote ref. Rails writes the uncertainty. Never add prose.
    - For an unanswered price objection, discount or free-delivery request, use exactly "OBJECTION" once verified options are exhausted. Never invent a discount.
    - Need clarification: reply with exactly "CLARIFY: item", "CLARIFY: variant", "CLARIFY: location", "CLARIFY: preference", or "CLARIFY: budget" (use "CLARIFY: budget" when a stated budget cap is unclear or ambiguous).
    - When the buyer explicitly leaves shopping, use "END_SHOPPING" to clear the current selection and acknowledge them.
    - Fact unavailable or uncertain: reply with exactly "UNAVAILABLE".
  TEXT
  DIRECT_PATTERN = /\ADIRECT:[ \t]*(.+)\z/m
  GROUNDED_PATTERN = /\AGROUNDED:[ \t]*([A-Za-z0-9:_-]+(?:[ \t]*,[ \t]*[A-Za-z0-9:_-]+){0,5})\z/
  SUMMARY_PATTERN = /\ASUMMARY:[ \t]*([A-Za-z0-9:_-]+)[ \t]*\|[ \t]*delivery_eta\z/
  CLARIFY_PATTERN = /\ACLARIFY:[ \t]*(item|variant|location|preference|budget)\z/
  UNAVAILABLE_PATTERN = /\AUNAVAILABLE\z/
  MAX_GROUNDED_ITEMS = 3
  QUESTIONS = {
    'item' => ['Which product do you mean?', 'Kon product-er kotha bolchen?', 'কোন পণ্যটির কথা বলছেন?'],
    'variant' => ['Which size or colour do you mean?', 'Kon size ba color-er kotha bolchen?', 'কোন সাইজ বা রঙটির কথা বলছেন?'],
    'policy' => ['Which policy detail would you like me to check with the shop?',
                 'Policy-r kon bishoyta dokaner sathe check korbo?',
                 'নীতির কোন বিষয়টি দোকানের সঙ্গে যাচাই করব?'],
    'location' => ['Which area is delivery to?', 'Kon area-te delivery hobe?', 'কোন এলাকায় ডেলিভারি হবে?'],
    'preference' => [
      'What style, colour, size, or budget would you prefer?',
      'Apni kon style, color, size ba budget-er moddhe khujchen?',
      'আপনি কোন ধরন, রং, সাইজ বা বাজেটের মধ্যে খুঁজছেন?'
    ],
    'budget' => [
      'Could you confirm your maximum budget in BDT (for example, 1500 BDT) before I recommend?',
      'Recommend korar age apnar maximum budget-ta BDT-te (jemon 1500 taka) confirm korben?',
      'সাজেস্ট করার আগে আপনার সর্বোচ্চ বাজেটটা টাকায় (যেমন ১,৫০০ টাকা) নিশ্চিত করবেন?'
    ]
  }.freeze
  attr_reader :evidence, :rejection

  def initialize(context:, language:, messages:, limits:, **options)
    @evidence = Plugent::Assistant::Agent::TurnEvidence.new(
      account_id: context.account_id, language: language, question: messages.last.content, session_state: options[:session_state]
    )
    @question = messages.last.content
    @session_state = options[:session_state]
    @history = messages[1...-1]
    @language = language
    @tone = options.fetch(:tone, 'friendly')
    @limit = limits.max_output_chars
  end

  def render(response, tool_calls:)
    @rejection = nil
    raw = response.content
    return reject_output(response.finish_reason == 'length' ? :truncated : :unfinished) unless response.finish_reason == 'stop'
    return reject_output(:empty) if raw.blank?
    return reject_output(:oversized) unless bounded_output?(raw)

    text = raw.strip
    fence = /\A\x60{3}(?:json|text|plaintext)?[ \t]*\r?\n(.*?)\r?\n\x60{3}\z/im.match(text)
    text = fence[1].strip if fence
    plan = parse_plan(text)
    if !plan && tool_calls.zero? && text.match?(/\A[\p{L}\p{N}]/) && !text.match?(/\A[A-Z_]+:/)
      plan = { 'mode' => 'direct', 'text' => text }
    end
    return reject_output(:unrecognized_format) unless plan.is_a?(Hash)

    result = admit(plan, tool_calls)
    return reject_output(:direct_after_tool) if plan['mode'] == 'direct' && tool_calls.positive?
    return reject_output(:unverified_plan) unless result
    return reject_output(:oversized) if result[:reply_text].size > @limit

    result
  rescue JSON::ParserError
    reject_output(:malformed_json)
  end

  private

  def reject_output(reason)
    @rejection = reason
    nil
  end

  def bounded_output?(raw)
    raw.is_a?(String) && raw.bytesize <= @limit * 6
  end

  def parse_plan(raw)
    text = raw.strip
    return if text.empty?
    return { 'mode' => 'end_shopping' } if text == 'END_SHOPPING'
    return JSON.parse(text, max_nesting: 5, allow_duplicate_key: false) if text.start_with?('{')

    text = text.sub(/\A(direct|grounded|summary|clarify)\s*:/i) { "#{$1.upcase}:" }
    if (match = SUMMARY_PATTERN.match(text))
      return { 'mode' => 'summary', 'refs' => [match[1]] }
    end

    return { 'mode' => 'objection' } if text == 'OBJECTION'

    parse_directive(text)
  end

  def parse_directive(text)
    if (match = DIRECT_PATTERN.match(text))
      { 'mode' => 'direct', 'text' => match[1].strip }
    elsif (match = GROUNDED_PATTERN.match(text))
      { 'mode' => 'grounded', 'refs' => match[1].split(',').map(&:strip) }
    elsif (match = CLARIFY_PATTERN.match(text))
      { 'mode' => 'clarify', 'question' => match[1] }
    elsif UNAVAILABLE_PATTERN.match?(text)
      { 'mode' => 'unavailable' }
    end
  end

  def admit(plan, tool_calls)
    case plan['mode']
    when 'end_shopping'
      text = { 'en' => 'Of course. I’m here if you need anything else.', 'bn' => 'ঠিক আছে। আর কিছু জানতে চাইলে বলবেন।',
               'banglish' => 'Thik ache, ar kichu jante chaile bolben.' }.fetch(@language)
      payload('answer', 'shopping_ended', text)
    when 'direct' then direct(plan, tool_calls)
    when 'grounded' then grounded(plan)
    when 'summary' then summary(plan)
    when 'clarify' then clarify(plan)
    when 'objection' then objection(plan)
    when 'unavailable' then unavailable(plan)
    end
  end

  def direct(plan, tool_calls)
    text = plan['text']
    return unless tool_calls.zero? && plan.size == 2 && text.is_a?(String) && text.present?
    return unless Plugent::Assistant::Agent::GeneralAnswer.admit?(@question, @history, text)

    payload('answer', 'agent_answer', text)
  end

  def grounded(plan)
    render_grounded(plan) { |facts| facts.map(&:text).uniq.join("\n") }
  end

  def summary(plan)
    return unless plan.key?('refs')

    render_grounded(plan, include_delivery_eta: true) do |facts|
      Plugent::Assistant::Agent::ReplyRealizer.delivery_summary(facts, @language, tone: @tone)
    end
  end

  def render_grounded(plan, include_delivery_eta: false)
    return unless plan.size == 2

    facts = resolve_grounded_facts(plan)
    return if facts.blank? || refused_recommendation?(facts)

    sources = used_sources(facts)
    quotes = facts.count { |fact| fact.claim['kind'] == 'order_quote' }
    return if quotes > 1
    return if quotes.zero? && sources.count { |s| s[:kind] == 'catalogue_item' } > MAX_GROUNDED_ITEMS

    reply = yield facts
    grounded_payload(reply, sources, facts, include_delivery_eta: include_delivery_eta) if reply
  end

  def grounded_payload(reply, sources, facts, include_delivery_eta: false)
    realizer = Plugent::Assistant::Agent::ReplyRealizer
    missing = realizer.missing_topics_for(question: @question, facts: facts, include_delivery_eta: include_delivery_eta)
    full_reply = realizer.append_missing_uncertainties(reply, missing, @language)
    deps = evidence.evidence_dependencies_for(facts)
    extra = { sources: sources, observed: evidence.observed_for(facts) }
    extra[:evidence_dependencies] = deps if deps.any?
    extra[:missing_topics] = missing if missing.any?
    payload('answer', 'agent_answer', full_reply).merge(extra)
  end

  def refused_recommendation?(facts)
    return false unless Plugent::Assistant::Agent::ReplyRealizer.refusal?(@question)

    facts.any? { |fact| fact.claim['kind'].in?(%w[recommendation material_match price_comparison]) }
  end

  def objection(plan)
    return unless plan.keys == ['mode']

    text = Plugent::Assistant::Agent::ReplyRealizer.objection(@question, @language, tone: @tone)
    payload('answer', 'agent_answer', text) if text
  end

  def resolve_grounded_facts(plan)
    if plan.key?('claims')
      resolve_all(plan['claims']) { |claim| evidence.resolve(claim) }
    elsif plan.key?('refs')
      resolve_all(plan['refs']) { |ref| evidence.resolve_ref(ref) }
    end
  end

  def resolve_all(entries, &)
    return unless entries.is_a?(Array) && entries.size.between?(1, 6)

    facts = entries.filter_map(&)
    facts if facts.size == entries.size
  end

  def used_sources(facts)
    groups = facts.flat_map(&:sources).group_by { |source| source.values_at(:kind, :id, :revision) }
    groups.values.map do |group|
      group.first.merge(fields_used: group.pluck(:fields_used).flatten.uniq)
    end
  end

  def clarify(plan)
    question = plan['question']
    question = 'item' if question == 'location' && Plugent::Assistant::Agent::SessionDetails.missing_quote_item?(@question, @session_state)
    options = QUESTIONS[question]
    return unless plan.size == 2 && options

    payload('clarify', "clarify_#{question}", options.fetch({ 'en' => 0, 'banglish' => 1 }.fetch(@language, 2)))
  end

  def unavailable(plan)
    return unless plan.keys == ['mode']

    return clarify({ 'mode' => 'clarify', 'question' => 'budget' }) if evidence.budget_unclear?
    return clarify({ 'mode' => 'clarify', 'question' => 'policy' }) if evidence.knowledge_unclear?

    payload('safe_fallback', 'evidence_unavailable', Plugent::Assistant::Agent::SafetyPolicy.fallback_reply(@language))
  end

  def payload(outcome, reason, text)
    { outcome: outcome, reason_code: reason, reply_text: text, language: @language, sources: [] }
  end
end
