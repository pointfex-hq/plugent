# frozen_string_literal: true

module Plugent::Assistant::PreviewDiagnostics
  TOOLS = %w[list_catalogue_overview search_catalogue get_product_details get_delivery_fee search_shop_knowledge calculate_quote].freeze
  TYPES = %w[tool_call model_round budget_rejected provider_error safety_policy fallback request_prepared].freeze
  FAILURES = %w[provider_unavailable provider_timeout provider_quota provider_unconfigured provider_capability_unsupported
                provider_circuit_open provider_pricing_unconfigured provider_auth_failed attempt_fenced stale_generation
                invalid_output budget_unavailable budget_exhausted shop_quota_exceeded platform_quota_exceeded
                provider_paused provider_rate_limited preview_turn_busy turn_timeout duplicate_tool_call
                invalid_input abuse_boundary evidence_unavailable unsafe_prompt stale_evidence
                customer_rate_limited].freeze

  module_function

  def failure(value)
    FAILURES.include?(value) ? value : 'provider_unavailable'
  end

  def trace(value)
    return unless value.is_a?(Hash)

    events = value[:events].is_a?(Array) ? value[:events].first(32) : []
    {
      provider: %w[groq gemini openai_compatible].include?(value[:provider]) ? value[:provider] : nil,
      model: known_model(value[:model]),
      rounds: number(value[:rounds]), attempts: number(value[:attempts]), tool_calls: number(value[:tool_calls]),
      duration_ms: number(value[:duration_ms]), reserved_micro_bdt: number(value[:reserved_micro_bdt]),
      usage: usage(value[:usage]),
      events: events.filter_map { |entry| event(entry) }
    }
  end

  # Token counts only. Cached input stays absent when the provider did not report it.
  def usage(value)
    return unless value.is_a?(Hash)

    %i[input_tokens output_tokens cached_input_tokens].index_with { |key| number(value[key]) }.compact
  end

  def known_model(value)
    return unless value.is_a?(String) && value.bytesize.between?(1, 100)

    names = %w[PLUGENT_GROQ_MODEL PLUGENT_GEMINI_MODEL PLUGENT_OPENAI_COMPATIBLE_MODEL PLUGENT_LLM_MODEL]
    value if value == 'openai/gpt-oss-20b' || names.any? { |name| ENV[name] == value }
  end

  def event(entry)
    return unless entry.is_a?(Hash) && TYPES.include?(entry[:type])

    {
      type: entry[:type], round: number(entry[:round]), duration_ms: number(entry[:duration_ms]),
      tool: TOOLS.include?(entry[:tool]) ? entry[:tool] : nil,
      status: %w[ok error rejected].include?(entry[:status]) ? entry[:status] : nil,
      matches: matches(entry)
    }.merge(diagnostic_fields(entry)).compact
  end

  # Search match counts by kind (exact, keyword, spelling, meaning). Numbers only.
  def matches(entry)
    return unless entry[:type] == 'tool_call' && entry[:matches].is_a?(Hash)

    counts = Plugent::Assistant::Tools::SearchText::MATCH_KINDS.index_with { |kind| number(entry[:matches][kind]) }.compact
    counts.presence
  end

  def diagnostic_fields(entry)
    classifier = Plugent::Assistant::ProviderErrorClassifier
    {
      http_status: http_status(entry[:http_status]),
      stage: classifier.allowlisted_stage(entry[:stage]),
      failure_class: classifier.allowlisted_failure_class(entry[:failure_class]),
      provider_error_code: classifier.allowlisted_error_code(entry[:provider_error_code]),
      wire_bytes: number(entry[:wire_bytes]),
      estimated_input_tokens: number(entry[:estimated_input_tokens]),
      request_contract_bytes: number(entry[:request_contract_bytes]),
      response_contract_bytes: number(entry[:response_contract_bytes]),
      system_bytes: number(entry[:system_bytes]), tool_history_bytes: number(entry[:tool_history_bytes]),
      tool_definitions_bytes: number(entry[:tool_definitions_bytes])
    }.merge(fallback_fields(entry)).merge(round_usage(entry))
  end

  def fallback_fields(entry)
    return {} unless entry[:type] == 'fallback'

    {
      intent: (entry[:intent] if Plugent::Assistant::FailureFallback::INTENTS.include?(entry[:intent])),
      classification_source: ('buyer_text_rule' if entry[:classification_source] == 'buyer_text_rule'),
      fallback_version: (1 if entry[:fallback_version] == 1)
    }.compact
  end

  def round_usage(entry)
    return {} unless entry[:type] == 'model_round' && entry[:usage].is_a?(Hash)

    { input_tokens: number(entry[:usage][:input_tokens]), cached_input_tokens: number(entry[:usage][:cached_input_tokens]) }
  end

  def http_status(value)
    value if value.is_a?(Integer) && value.between?(100, 599)
  end

  def number(value)
    value if value.is_a?(Integer) && value.between?(0, 1_000_000_000_000)
  end
end
