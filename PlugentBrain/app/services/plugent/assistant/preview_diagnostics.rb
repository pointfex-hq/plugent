# frozen_string_literal: true

module Plugent::Assistant::PreviewDiagnostics
  TOOLS = %w[list_catalogue_overview search_catalogue get_product_details get_delivery_fee search_shop_knowledge calculate_quote].freeze
  TOOL_ERRORS = %w[unknown_tool malformed_arguments invalid_arguments invalid_argument_type invalid_argument_length
                   invalid_argument_range invalid_argument_value unexpected_argument missing_argument duplicate_tool_call
                   tool_execution_failed tool_result_too_large quantity_unavailable variant_required variant_unavailable
                   item_unavailable availability_unknown price_unavailable unknown_option unknown_attribute stale_cursor
                   missing_identifier invalid_quote_lines unsupported_currency].freeze
  TYPES = %w[tool_call model_round budget_rejected provider_error safety_policy output_rejected].freeze
  REJECTIONS = %w[final_tool_request truncated unfinished empty oversized malformed_json unrecognized_format direct_after_tool unverified_plan].freeze
  VALIDATION_STAGES = %w[agentic_answer agentic_final direct grounded summary clarify unavailable end_shopping objection unknown_mode invalid_reference
                         assertion needs_clarification unsafe_text seller_claim].freeze
  FAILURES = %w[provider_unavailable provider_timeout provider_quota provider_unconfigured provider_capability_unsupported
                provider_circuit_open provider_pricing_unconfigured provider_auth_failed attempt_fenced stale_generation
                invalid_output output_truncated budget_unavailable budget_exhausted shop_quota_exceeded platform_quota_exceeded
                provider_paused provider_rate_limited preview_turn_busy turn_timeout duplicate_tool_call
                quote_clarification invalid_input abuse_boundary evidence_unavailable unsafe_prompt stale_evidence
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
      prompt_bytes: number(value[:prompt_bytes]), settled_micro_bdt: number(value[:settled_micro_bdt]),
      usage: usage(value[:usage]),
      used_context: value[:used_context] == true,
      unresolved_count: number(value[:unresolved_count]),
      usage_incomplete: value[:usage_incomplete] == true,
      events: events.filter_map { |entry| event(entry) }
    }
  end

  # Token counts only. Cached input stays absent when the provider did not report it.
  def usage(value)
    return unless value.is_a?(Hash)

    %i[input_tokens output_tokens thinking_tokens cached_input_tokens].index_with { |key| number(value[key]) }.compact
  end

  def rejection(round, reason, stage, details = {})
    result = {
      type: 'output_rejected', round: number(round),
      reason: REJECTIONS.include?(reason.to_s) ? reason.to_s : nil,
      validation_stage: VALIDATION_STAGES.include?(stage.to_s) ? stage.to_s : nil
    }.compact
    case result[:validation_stage]
    when 'agentic_answer'
      result[:output_chars] = number(details[:output_chars])
      result[:character_limit] = number(details[:character_limit])
    when 'agentic_final'
      names = details[:requested_tools]
      result[:requested_tools] = TOOLS & names if names.is_a?(Array)
    end
    result.compact
  end

  def known_model(value)
    return unless value.is_a?(String) && value.bytesize.between?(1, 100)

    names = %w[PLUGENT_GROQ_MODEL PLUGENT_GEMINI_MODEL PLUGENT_OPENAI_COMPATIBLE_MODEL PLUGENT_LLM_MODEL]
    value if value == 'openai/gpt-oss-20b' || names.any? { |name| ENV[name] == value }
  end

  def event(entry)
    return unless entry.is_a?(Hash) && TYPES.include?(entry[:type])
    return rejection(entry[:round], entry[:reason], entry[:validation_stage], entry) if entry[:type] == 'output_rejected'

    {
      output_chars: number(entry[:output_chars]),
      finish_reason: (%w[stop tool_calls length].include?(entry[:finish_reason]) ? entry[:finish_reason] : nil),
      type: entry[:type], round: number(entry[:round]), duration_ms: number(entry[:duration_ms]),
      tool: (entry[:tool] if TOOLS.include?(entry[:tool]) || (entry[:status] == 'rejected' && entry[:tool] == 'unknown_tool')),
      error: (entry[:error] if entry[:type] == 'tool_call' && TOOL_ERRORS.include?(entry[:error])),
      status: %w[ok error rejected].include?(entry[:status]) ? entry[:status] : nil,
      calculation: (%w[complete conditional partial failed].include?(entry[:calculation]) && entry[:tool] == 'calculate_quote' ? entry[:calculation] : nil),
      coverage: (%w[partial complete].include?(entry[:coverage]) ? entry[:coverage] : nil),
      policy_scope: (%w[shop item variant].include?(entry[:policy_scope]) ? entry[:policy_scope] : nil),
      matches: matches(entry)
    }.merge(diagnostic_fields(entry)).merge(tool_fields(entry[:tool], entry)).compact
  end

  # Project server-resolved identities only. Never echo a requested ID from a failed lookup.
  def tool_fields(tool, data)
    case tool
    when 'calculate_quote'
      { resolved_lines: resolved_lines(data[:resolved_lines]), location_status: location_status(data) }.compact
    when 'get_delivery_fee'
      { location_status: location_status(data) }.compact
    when 'get_product_details', 'search_shop_knowledge'
      ids = { resolved_item_id: number(data[:resolved_item_id]), resolved_variant_id: number(data[:resolved_variant_id]) }
      ids.compact.merge(page_fields(data))
    when 'search_catalogue'
      catalogue_fields(data)
    else
      {}
    end
  end

  def page_fields(data)
    flags = data.slice(:scan_complete, :all_returned).select { |_, value| [true, false].include?(value) }
    flags.merge(offset: number(data[:offset])).compact
  end

  def catalogue_fields(data)
    fields = page_fields(data)
    fields[:sort] = data[:sort] if %w[price_asc price_desc relevance].include?(data[:sort])
    keys = Plugent::Assistant::Tools::AgenticSearch::SCHEMA.fetch(:properties).keys.map(&:to_s)
    %i[filters_applied filters_relaxed].each do |key|
      fields[key] = data[key] & keys if data[key].is_a?(Array)
    end
    fields
  end

  def location_status(data)
    data[:location_status] if %w[absent removed supplied].include?(data[:location_status])
  end

  def resolved_lines(lines)
    return unless lines.is_a?(Array)

    lines.first(Plugent::Assistant::Tools::CalculateQuote::MAX_LINES).filter_map do |line|
      next unless line.is_a?(Hash) && valid_line?(line)

      line.slice(:item_id, :variant_id, :quantity).compact
    end.presence
  end

  def valid_line?(line)
    quantity = number(line[:quantity])
    return false unless quantity && quantity.between?(1, Plugent::Assistant::Tools::CalculateQuote::MAX_QUANTITY)
    return false unless number(line[:item_id])&.positive?

    line[:variant_id].nil? || number(line[:variant_id])&.positive?
  end

  # Describe only what the server read. Neither tool arguments nor the reply are verified.
  def read_status(tool, result)
    data = result[:data].is_a?(Hash) ? result[:data] : {}
    return { calculation: calculation(result[:ok], data), resolved_lines: resolved_lines(data[:lines]) }.compact if tool == 'calculate_quote'
    return {} unless result[:ok]

    status = resolved_read(tool, data)
    if data.key?(:all_returned)
      status[:coverage] = data[:all_returned] ? 'complete' : 'partial'
    elsif data[:truncated] || data.dig(:item, :partial_read) || data.dig(:item, :next_cursor)
      status[:coverage] = 'partial'
    end
    status
  end

  def resolved_read(tool, data)
    case tool
    when 'get_product_details'
      { resolved_item_id: number(data.dig(:item, :id)) }.compact
    when 'search_shop_knowledge'
      scope = data[:scope]
      return page_fields(data) unless scope.is_a?(Hash)

      kind = scope[:item_id] ? 'item' : 'shop'
      kind = 'variant' if scope[:variant_id]
      page_fields(data).merge(policy_scope: kind, resolved_item_id: number(scope[:item_id]), resolved_variant_id: number(scope[:variant_id])).compact
    when 'search_catalogue'
      catalogue_fields(data)
    else
      {}
    end
  end

  def calculation(ok, data)
    return 'failed' unless data[:lines].is_a?(Array) && data[:lines].any?
    return 'partial' unless ok && !data[:offer_unresolved] && data[:rejected_lines].blank?
    return 'conditional' if data[:needs_zone_choice] || data[:conditional_totals_bdt].present?
    return 'partial' if data[:needs_location] || data[:total_bdt].blank?

    'complete'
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
      retry_after_seconds: number(entry[:retry_after_seconds]),
      stage: classifier.allowlisted_stage(entry[:stage]),
      failure_class: classifier.allowlisted_failure_class(entry[:failure_class]),
      provider_error_code: classifier.allowlisted_error_code(entry[:provider_error_code]),
      wire_bytes: number(entry[:wire_bytes]),
      estimated_input_tokens: number(entry[:estimated_input_tokens])
    }.merge(round_usage(entry))
  end

  def round_usage(entry)
    return {} unless entry[:type] == 'model_round'

    # The preview store also filters already projected events on GET and replay.
    counts = entry[:usage].is_a?(Hash) ? entry[:usage] : entry
    { input_tokens: number(counts[:input_tokens]), cached_input_tokens: number(counts[:cached_input_tokens]) }
  end

  def http_status(value)
    value if value.is_a?(Integer) && value.between?(100, 599)
  end

  def number(value)
    value if value.is_a?(Integer) && value.between?(0, 1_000_000_000_000)
  end
end
