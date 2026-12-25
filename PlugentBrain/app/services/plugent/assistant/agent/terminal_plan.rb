# frozen_string_literal: true

class Plugent::Assistant::Agent::TerminalPlan
  PROMPT = <<~TEXT
    Answer naturally in the buyer's language. Return one JSON object or prefer submit_reply with ordered parts.
    Shop answer: {"mode":"grounded","parts":[{"text":"optional wording"},{"ref":"exact claims[].ref"}]}.
    Cover every need across languages. For each unknown condition add {"gap":"short exact buyer phrase"} using words only.
    No blanket yes. Each current-turn ref renders a complete verified block. Keep seller facts, numbers, availability,
    policies and commitments in refs. Keep prose self-contained for advice, acknowledgement, uncertainty or a question.
    Never qualify a ref, promise action or repeat tool errors. Check existing results first. Search candidates need details.
    Quotes are simulations. Require exact buyer quantities, options and destination. Never guess. Correct quote_mismatch
    or ask for the missing detail. Only quote refs may state totals. Never claim contact, an order or a reservation.
    General or unrelated chat: {"mode":"direct","text":"reply"}. Skip reads. General knowledge cannot establish shop facts.
    Clarify: {"mode":"clarify","question":"item|variant|location|preference|budget|policy|detail","text":"question"}.
    Choose one field, detail for unfamiliar topics. Ask one useful question. Item before location. Clarify ambiguous policies or budgets.
    Unknown even on turn one: read relevant published facts if available. Never repeat searches to prove a negative.
    Use report_uncertainty with text explaining what needs checking, or {} for a localized Owner referral. Without that tool
    use {"mode":"unavailable","text":"explanation"}. Do not assume that a service is offered or refused.
    Explicit end: {"mode":"end_shopping","text":"acknowledgement"}.
  TEXT
  DIRECT_PATTERN = /\ADIRECT:[ \t]*(.+)\z/m
  GROUNDED_PATTERN = /\AGROUNDED:[ \t]*([A-Za-z0-9:_-]+(?:[ \t]*,[ \t]*[A-Za-z0-9:_-]+){0,5})\z/
  SUMMARY_PATTERN = /\ASUMMARY:[ \t]*([A-Za-z0-9:_-]+)[ \t]*\|[ \t]*delivery_eta\z/
  MAX_GROUNDED_ITEMS = 3
  CLARIFICATION_TOPICS = %w[item variant location preference budget policy detail].freeze
  UNSAFE_PROSE = /[\p{Cc}\p{Cf}\p{N}<>\x60\[\]{}]|[[:punct:]]{3,}/

  # Screen the entire sentence after normalizing only the addressee of a
  # referral. Keep all qualifiers and commercial assertions visible to checks.
  OWNER_REFERENCE = /
    \b(?:the\s+)?(?:shop|store)\s+owner\b|
    \bdokan(?:er)?\s+(?:malik|owner)\b|
    দোকানের\s+মালিক
  /ix
  CONTACT_ACTION = /
    \b(?:contacted|notified|forwarded|escalated|messaged|informed|alerted)\b|
    \b(?:i|we)(?:['’]ll|\s+(?:will|can|already))\s+(?:contact|message|ask|tell|notify|forward|escalate)\b|
    (?:জানিয়ে\s+দিয়েছি|জানিয়ে\s+দিয়েছি|যোগাযোগ\s+করেছি|জানাবো|জানাব)\b|
    \b(?:janiyechi|janiye\s+diyechi|janabo)\b
  /ix

  # A plain answer at any stage is never a source of facts. Only recognize
  # standalone expressions of uncertainty and referrals, in the buyer's language.
  UNCERTAINTY = /
    \A(?:sorry[,! ]*|unfortunately[, ]*|দুঃখিত[, ]*|dukkhito[, ]*)?
    (?:
      (?:i|we)(?:['’]m|\s+am|\s+are)?\s+(?:not\s+(?:sure|certain)|unsure|cannot\s+confirm|can['’]t\s+confirm|don['’]t\s+know|do\s+not\s+know)|
      (?:ami\s+)?(?:nishchit\s+noi|sure\s+na|confirm\s+korte\s+parchi\s+na)|
      (?:আমি\s+)?(?:নিশ্চিত\s+নই|জানি\s+না|নিশ্চিত\s+করতে\s+পারছি\s+না)
    )
  /ix
  REFERRAL = /
    \A(?:(?:please|you\s+(?:can|could|may)|could\s+you)\s+)?(?:ask|check\s+with|contact|confirm\s+with)\s+(?:the\s+)?(?:shop\s+|store\s+)?owner\b|
    \A(?:দোকানের\s+মালিক|(?:shop\s+owner|dokaner\s+malik))
  /ix
  ADDED_ASSERTION = /[;:]|\b(?:but|however|though|(?:we|they)\s+(?:can|do|will|are|offer|provide|accept)(?!\s+not\b)|confirmed|definitely|kintu)\b|কিন্তু|তবে/i

  REFERRALS = {
    'en' => 'I’m not sure about that. Could you check with the shop owner directly?',
    'bn' => 'এটা নিশ্চিত করে বলতে পারছি না। দোকানের মালিকের সঙ্গে সরাসরি কথা বলে জেনে নিতে পারেন।',
    'banglish' => 'Eta niye ami sure na. Shop owner-er sathe sorasori kotha bole confirm kore nite paren.'
  }.freeze

  def self.referral(language, reason = 'evidence_unavailable')
    { outcome: 'safe_fallback', reason_code: reason, language: language,
      reply_text: REFERRALS.fetch(language, REFERRALS['en']), sources: [] }
  end

  attr_reader :evidence, :rejection, :rejection_stage, :uncertainty_requested

  def initialize(context:, language:, messages:, limits:, **options)
    @evidence = Plugent::Assistant::Agent::TurnEvidence.new(
      account_id: context.account_id, language: language, question: messages.last.content, session_state: options[:session_state]
    )
    @question = messages.last.content
    @session_state = options[:session_state]
    @history = messages[1...-1].reject { |message| message.role == 'system' }
    @language = language
    @tone = options.fetch(:tone, 'friendly')
    @limit = limits.max_output_chars
  end

  def render(response, tool_calls:)
    @partial_refs = nil
    @rejection = @rejection_stage = nil
    @uncertainty_requested = false
    raw = response.content
    return reject_output(response.finish_reason == 'length' ? :truncated : :unfinished) unless response.finish_reason == 'stop'
    return reject_output(:empty) if raw.blank?
    return reject_output(:oversized) unless bounded_output?(raw)

    text = raw.strip
    fence = /\A\x60{3}(?:json|text|plaintext)?[ \t]*\r?\n(.*?)\r?\n\x60{3}\z/im.match(text)
    text = fence[1].strip if fence
    return reject_output(:malformed_json) if !text.start_with?('{', '[') && text.match?(/[{}]/)
    plan = normalize_plan(parse_plan(text))
    plan = uncertainty_plan(plan, text)
    if !plan && tool_calls.zero? && text.match?(/\A[\p{L}\p{N}]/) && !text.match?(/\A[A-Z_]+:/)
      plan = { 'mode' => 'direct', 'text' => text }
    end
    return reject_output(:unrecognized_format) unless plan.is_a?(Hash)

    # Log only fixed categories, never provider text, arbitrary mode names or references.
    @rejection_stage = %w[direct grounded summary clarify unavailable end_shopping objection].include?(plan['mode']) ? plan['mode'] : :unknown_mode
    result = admit(plan, tool_calls)
    return reject_output(:unverified_plan) unless result
    return reject_output(:oversized) if result[:reply_text].size > @limit

    result
  rescue JSON::ParserError
    reject_output(:malformed_json)
  end

  def verified_quote
    ref = evidence.recoverable_quote
    verified_selection([ref]) if ref
  end

  def verified_selection(refs)
    result = grounded({ 'mode' => 'grounded', 'refs' => refs })
    result if result && result[:reply_text].size <= @limit
  end

  # A rejected sentence is never edited into a supposedly safe one. Rebuild
  # only the selected, independently authorized fields from the current turn.
  def verified_parts
    return unless @partial_refs && @rejection == :unverified_plan

    result = verified_selection(@partial_refs)
    return unless result

    return result if result[:unresolved_count].to_i.positive?

    reply = [result[:reply_text], remaining_note].join("\n\n")
    result.merge(reply_text: reply, unresolved_count: 1) if reply.size <= @limit
  end

  def remaining_note
    note = {
      'bn' => 'বাকি তথ্য নিশ্চিত করতে পারছি না।',
      'mixed' => 'বাকি তথ্য confirm করতে পারছি না।',
      'banglish' => 'Baki tottho confirm korte parchi na.',
      'en' => 'I can’t confirm the remaining details.'
    }
    note.fetch(@language, note['en'])
  end

  # Local opt-in (relaxedReplies in live.json). Off by default and never for customers.
  def self.relaxed?
    ENV['PLUGENT_RELAXED_REPLIES'] == 'true'
  end

  # Relaxed mode shows the model's own wording when its plan fails verification.
  # Current refs still render as verified blocks, but the reply carries no sources,
  # quote or cart change, and Test Chat labels it unverified.
  def relaxed_reply(response)
    return unless response.finish_reason == 'stop'

    text = relaxed_text(response.content)
    return if text.blank? || text.strip.size > @limit

    payload('answer', 'unverified_model_text', text.strip).merge(observed: {})
  end

  private

  def relaxed_text(raw)
    return unless raw.is_a?(String) && raw.strip.present?

    text = raw.strip
    fence = /\A\x60{3}(?:json|text|plaintext)?[ \t]*\r?\n(.*?)\r?\n\x60{3}\z/im.match(text)
    text = fence[1].strip if fence
    return text unless text.start_with?('{', '[')

    plan = JSON.parse(text, max_nesting: 5)
    plan = { 'parts' => plan } if plan.is_a?(Array)
    return unless plan.is_a?(Hash)

    parts = plan['parts'].is_a?(Array) ? plan['parts'] : Array(plan['refs']).map { |ref| { 'ref' => ref } }
    return plan['text'] if parts.empty? && plan['text'].is_a?(String)

    parts.filter_map { |part| relaxed_part(part) }.join("\n\n")
  rescue JSON::ParserError
    nil
  end

  def relaxed_part(part)
    return part if part.is_a?(String)
    return unless part.is_a?(Hash)
    return part['text'] if part['text'].is_a?(String)

    fact = evidence.resolve_ref(part['ref'])
    Plugent::Assistant::Agent::ReplyRealizer.grounded([fact], @language) if fact
  end

  # Normalize only unambiguous transport differences. Preserve extra keys
  # and all supplied content so validation cannot silently drop a claim.
  def normalize_plan(plan)
    return plan unless plan.is_a?(Hash)

    plan = plan.dup
    plan['mode'] = plan['mode'].strip.downcase if plan['mode'].is_a?(String)
    if plan['mode'] == 'grounded' && plan['parts'].is_a?(Array)
      plan['parts'] = plan['parts'].map do |part|
        next part unless part.is_a?(Hash) && (part.keys - %w[text ref gap]).empty?

        part.compact
      end
    end
    if plan['mode'] == 'clarify' && plan['text'].is_a?(String)
      topic = plan['question']
      return plan unless topic.nil? || topic.is_a?(String)

      topic = topic.to_s.strip.downcase
      plan['question'] = CLARIFICATION_TOPICS.include?(topic) ? topic : 'detail'
    end
    plan
  end

  def uncertainty_plan(plan, raw)
    text = case plan
           when nil then raw
           when Hash
             if plan.keys == ['text'] || (plan['mode'] == 'direct' && plan.size == 2)
               plan['text']
             elsif plan.keys.sort == %w[mode parts] && plan['mode'] == 'grounded' && plan['parts'].is_a?(Array) &&
                   plan['parts'].one? && plan['parts'].first.is_a?(Hash) && plan['parts'].first.keys == ['text']
               plan['parts'].first['text']
             end
           end
    return plan unless text.is_a?(String) && safe_prose?(text) && !added_assertion?(text)

    sentences = text.split(/[.!?।]+/).map(&:strip).reject(&:empty?)
    return plan unless sentences.size.between?(1, 2) && UNCERTAINTY.match?(sentences.first)
    return plan if sentences.size == 2 && !REFERRAL.match?(sentences.last)

    { 'mode' => 'unavailable', 'text' => text }
  end

  def reject_at(stage)
    @rejection_stage = stage
    nil
  end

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
    if text.start_with?('{', '[')
      value = JSON.parse(text, max_nesting: 5, allow_duplicate_key: false)
      value = { 'refs' => value } if value.is_a?(Array)
      return value.merge('mode' => 'grounded') if value.keys == ['refs'] || value.keys == ['parts']

      return value
    end
    return { 'mode' => 'grounded', 'refs' => [text] } if text.match?(/\A[\w:-]+\z/) && evidence.resolve_ref(text)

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
    end
  end

  def admit(plan, tool_calls)
    case plan['mode']
    when 'end_shopping' then nonfactual(plan, 'answer', 'shopping_ended')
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
    return unless plan.size == 2 && text.is_a?(String) && text.present?
    return if tool_calls.positive? && (!safe_prose?(text) || added_assertion?(text))
    return unless Plugent::Assistant::Agent::GeneralAnswer.admit?(@question, @history, text)

    payload('answer', 'agent_answer', text).merge(observed: {})
  end

  def grounded(plan)
    unless plan.key?('parts')
      return render_grounded(plan) { |facts| Plugent::Assistant::Agent::ReplyRealizer.grounded(facts, @language) }
    end

    parts = plan['parts']
    return unless plan.size == 2 && parts.is_a?(Array) && parts.size.between?(1, 12)
    return unless parts.all? { |part| part.is_a?(Hash) && part.size == 1 && part.keys.first.in?(%w[ref text gap]) }

    refs = parts.select { |part| part.key?('ref') }.map { |part| part['ref'] }
    return unless refs.size.between?(1, 6) && refs.uniq.size == refs.size

    facts = refs.map { |ref| evidence.resolve_ref(ref) }
    return reject_at(:invalid_reference) if facts.any?(&:nil?)
    return if refused_recommendation?(facts)

    gaps = parts.filter_map { |part| part['gap'] }
    return unless gaps.size == parts.count { |part| part.key?('gap') }
    return unless gaps.uniq.size == gaps.size && gaps.all? { |phrase| valid_gap?(phrase) }

    prose = parts.select { |part| part.key?('text') }.map { |part| part['text'] }
    # No recovery from bad references, a rejected quote, ambiguous options,
    # mixed products, or malformed parts. Those need a new selection.
    if gaps.empty? && prose.all?(String) && evidence.independent_item_fields?(facts)
      @partial_refs = refs
    end
    return unless prose.all? { |text| safe_prose?(text) }
    if prose.any?
      return reject_at(:assertion) if prose.any? { |text| text.strip.match?(/\A(?:yes|sure|of course|ji|হ্যাঁ|জি|অবশ্যই)(?:[,.!।\s]|\z)/i) }

      combined = prose.join(' ')
      return unless safe_prose?(combined)
      return reject_at(:assertion) if added_assertion?(combined)
    end

    sources = used_sources(facts)
    quotes = facts.count { |fact| fact.claim['kind'] == 'order_quote' }
    return if quotes > 1
    return if quotes.zero? && sources.count { |source| source[:kind] == 'catalogue_item' } > MAX_GROUNDED_ITEMS

    facts_by_ref = refs.zip(facts).to_h
    reply = parts.map do |part|
      next part['text'].strip if part.key?('text')
      next gap_reply(part['gap']) if part.key?('gap')

      Plugent::Assistant::Agent::ReplyRealizer.grounded([facts_by_ref.fetch(part['ref'])], @language)
    end.join("\n\n")
    grounded_payload(reply, sources, facts, gaps: gaps)
  end

  def valid_gap?(phrase)
    return false unless phrase.is_a?(String) && phrase.size.between?(1, 64) && phrase.match?(/\A\p{L}[\p{L}\p{M} ]*\z/)
    return false unless phrase == phrase.squish && safe_prose?(phrase) && !added_assertion?(phrase)

    @question.match?(/(?<![\p{L}\p{M}\p{N}])#{Regexp.escape(phrase)}(?![\p{L}\p{M}\p{N}])/)
  end

  def gap_reply(phrase)
    case @language
    when 'bn', 'mixed' then "“#{phrase}” সম্পর্কে নিশ্চিত তথ্য নেই।"
    when 'banglish' then "“#{phrase}” niye confirm korte parchi na."
    else "I can’t confirm “#{phrase}”."
    end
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
    return reject_at(:invalid_reference) if facts.blank?
    return if refused_recommendation?(facts)

    sources = used_sources(facts)
    quotes = facts.count { |fact| fact.claim['kind'] == 'order_quote' }
    return if quotes > 1
    return if quotes.zero? && sources.count { |s| s[:kind] == 'catalogue_item' } > MAX_GROUNDED_ITEMS

    reply = yield facts
    grounded_payload(reply, sources, facts, include_delivery_eta: include_delivery_eta) if reply
  end

  def grounded_payload(reply, sources, facts, include_delivery_eta: false, gaps: [])
    realizer = Plugent::Assistant::Agent::ReplyRealizer
    omitted = evidence.omitted_fields(facts, gaps: gaps)
    if omitted.any? && facts.size + omitted.size <= 6
      extended = [reply, realizer.grounded(omitted, @language)].join("\n\n")
      if extended.size <= @limit
        reply = extended
        facts += omitted
        sources = used_sources(facts)
      end
    end
    missing = realizer.missing_topics_for(question: @question, facts: facts, include_delivery_eta: include_delivery_eta)
    full_reply = realizer.append_missing_uncertainties(reply, missing, @language)
    # Independently check explicit published labels and separately punctuated
    # questions. An omission may add uncertainty, never a new claim.
    uncovered = evidence.requested_keys(facts, gaps) - facts.map { |fact| fact.claim['kind'] }
    clauses = @question.scan(/[^?？؟]+[?？؟]+/).count { |part| part.match?(/\p{L}/) }
    known_gaps = gaps.size + missing.size
    outstanding = [uncovered.size, clauses - facts.size - known_gaps, 0].max
    full_reply = [full_reply, remaining_note].join("\n\n") if outstanding.positive?
    deps = evidence.evidence_dependencies_for(facts)
    extra = { sources: sources, observed: evidence.observed_for(facts) }
    proposal = evidence.proposal_for(facts)
    extra[:quote_preview] = proposal if proposal
    extra[:evidence_dependencies] = deps if deps.any?
    extra[:missing_topics] = missing if missing.any?
    extra[:unresolved_count] = known_gaps + outstanding if (known_gaps + outstanding).positive?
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
    topic = plan['question']
    text = plan['text']
    return unless plan.size == 3 && CLARIFICATION_TOPICS.include?(topic) && safe_prose?(text)
    return reject_at(:assertion) if added_assertion?(text)
    return if topic == 'location' && Plugent::Assistant::Agent::SessionDetails.missing_quote_item?(@question, @session_state)

    payload('clarify', "clarify_#{topic}", text.strip)
  end

  def added_assertion?(text)
    normalized = text.unicode_normalize(:nfkc)
    # A dependent question about a capability does not assert that capability.
    if UNCERTAINTY.match?(normalized)
      normalized = normalized.sub(/\b(?:if|whether)\s+(?:we|they)\s+can\b/i, 'whether')
    end
    ADDED_ASSERTION.match?(normalized)
  end

  def unavailable(plan)
    @uncertainty_requested = true
    if evidence.budget_unclear? || evidence.knowledge_unclear?
      @uncertainty_requested = false
      return reject_at(:needs_clarification)
    end
    return self.class.referral(@language) if plan.keys == ['mode']
    return reject_at(:assertion) if plan['text'].is_a?(String) && added_assertion?(plan['text'])

    nonfactual(plan, 'safe_fallback', 'evidence_unavailable')
  end

  def nonfactual(plan, outcome, reason)
    text = plan['text']
    return unless plan.size == 2 && safe_prose?(text)

    payload(outcome, reason, text.strip)
  end

  def safe_prose?(text)
    return false unless text.is_a?(String) && text.present?

    normalized = text.unicode_normalize(:nfkc).gsub(/[\r\n\t]+/, ' ').strip
    return reject_at(:unsafe_text) if UNSAFE_PROSE.match?(normalized) || CONTACT_ACTION.match?(normalized)
    return reject_at(:seller_claim) if Plugent::Assistant::Agent::DirectReplyBoundary.seller_claim?(normalized.gsub(OWNER_REFERENCE, 'owner'))

    true
  end

  def payload(outcome, reason, text)
    { outcome: outcome, reason_code: reason, reply_text: text, language: @language, sources: [] }
  end
end
