# frozen_string_literal: true

class Plugent::Assistant::Agent::TerminalPlan
  PROMPT = <<~TEXT
    Finish with exactly one JSON object. For ordinary low-risk conversation, use {"mode":"direct","text":"..."} without tools.
    For seller facts, get product details, delivery fees or published knowledge. Search results alone are candidates.
    Copy up to six exact objects from the tool results' claims arrays in order: {"mode":"grounded","claims":[...]}.
    Never add text or values to a grounded plan. For a recorded material preference, select material_match when offered.
    When uncertain use {"mode":"clarify","question":"item"} (item, variant or location) or {"mode":"unavailable"}.
  TEXT
  QUESTIONS = {
    'item' => ['Which product do you mean?', 'Kon product-er kotha bolchen?', 'কোন পণ্যটির কথা বলছেন?'],
    'variant' => ['Which size or colour do you mean?', 'Kon size ba color-er kotha bolchen?', 'কোন সাইজ বা রঙটির কথা বলছেন?'],
    'location' => ['Which area is delivery to?', 'Kon area-te delivery hobe?', 'কোন এলাকায় ডেলিভারি হবে?']
  }.freeze
  attr_reader :evidence

  def initialize(context:, language:, messages:, limits:)
    @evidence = Plugent::Assistant::Agent::TurnEvidence.new(account_id: context.account_id, language: language, question: messages.last.content)
    @question = messages.last.content
    @history = messages[1...-1]
    @language = language
    @limit = limits.max_output_chars
  end

  def render(response, tool_calls:)
    raw = response.content
    return unless response.finish_reason == 'stop'
    return unless bounded_json?(raw)

    plan = JSON.parse(raw, max_nesting: 5, allow_duplicate_key: false)
    return unless plan.is_a?(Hash)

    result = admit(plan, tool_calls)
    result if result && result[:reply_text].size <= @limit
  rescue JSON::ParserError
    nil
  end

  private

  def bounded_json?(raw)
    raw.is_a?(String) && raw.bytesize <= @limit * 6
  end

  def admit(plan, tool_calls)
    case plan['mode']
    when 'direct' then direct(plan, tool_calls)
    when 'grounded' then grounded(plan)
    when 'clarify' then clarify(plan)
    when 'unavailable' then unavailable if plan.keys == ['mode']
    end
  end

  def direct(plan, tool_calls)
    text = plan['text']
    return unless tool_calls.zero? && plan.size == 2 && text.is_a?(String) && text.present?
    return unless Plugent::Assistant::Agent::GeneralAnswer.admit?(@question, @history, text)

    payload('answer', 'agent_answer', text)
  end

  def grounded(plan)
    claims = plan['claims']
    return unless plan.size == 2 && claims.is_a?(Array) && claims.size.between?(1, 6)

    facts = claims.filter_map { |claim| evidence.resolve(claim) }
    return unless facts.size == claims.size

    payload('answer', 'agent_answer', facts.map(&:text).uniq.join("\n")).merge(sources: used_sources(facts))
  end

  def used_sources(facts)
    groups = facts.flat_map(&:sources).group_by { |source| source.values_at(:kind, :id, :revision) }
    groups.values.map do |group|
      group.first.merge(fields_used: group.pluck(:fields_used).flatten.uniq)
    end
  end

  def clarify(plan)
    options = QUESTIONS[plan['question']]
    return unless plan.size == 2 && options

    payload('clarify', "clarify_#{plan['question']}", options.fetch({ 'en' => 0, 'banglish' => 1 }.fetch(@language, 2)))
  end

  def unavailable
    payload('safe_fallback', 'evidence_unavailable', Plugent::Assistant::Agent::SafetyPolicy.fallback_reply(@language))
  end

  def payload(outcome, reason, text)
    { outcome: outcome, reason_code: reason, reply_text: text, language: @language, sources: [] }
  end
end
