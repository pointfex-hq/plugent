# frozen_string_literal: true

class Plugent::Assistant::Agent::TurnTrace
  attr_reader :started, :turn_deadline, :rounds, :tool_calls, :sources, :turn_id, :claim_token, :expected_generation, :session_lock_key

  def initialize(started:, timeout_seconds:, initial_model:, clock:, **options)
    @started = started
    @turn_deadline = started + timeout_seconds
    @clock = clock
    @turn_id = options[:turn_id].presence || SecureRandom.uuid
    @claim_token = options[:claim_token].presence
    @expected_generation = options[:expected_generation]
    @session_lock_key = options[:session_lock_key].presence
    @dispatch_guard = options[:dispatch_guard]
    @rounds = 0
    @attempts = 0
    @tool_calls = 0
    @seen_calls = Hash.new(0)
    @events = []
    @sources = []
    initialize_accounting
    @provider = 'openai_compatible' if ENV['PLUGENT_LIVE_PROFILE'].present? && initial_model == ENV['PLUGENT_OPENAI_COMPATIBLE_MODEL']
    @model = initial_model
  end

  def current_claim?
    !@dispatch_guard || @dispatch_guard.call == true
  rescue Redis::BaseError, Plugent::RequestError
    false
  end

  def ensure_current_claim!
    return if current_claim?

    raise Plugent::Assistant::ReplyBudget::Rejected, 'attempt_fenced'
  end

  def remaining_seconds
    @turn_deadline - @clock.call
  end

  def next_round!
    @rounds += 1
  end

  def next_tool_call!
    @tool_calls += 1
  end

  def seen_count(call_key) = @seen_calls[call_key]

  def record_seen(call_key) = @seen_calls[call_key] += 1

  def call_key(tool_name, arguments)
    [tool_name, JSON.generate(canonical_structure(arguments))]
  end

  def record_safety_policy(reason_code, sources: [])
    @events << { type: 'safety_policy', reason_code: reason_code }
    @sources.concat(Array(sources))
  end

  def record_model_round(response, round_started)
    @provider = response.provider
    @model = response.model
    telemetry = response.telemetry.is_a?(Hash) ? response.telemetry : {}
    response_bytes = record_response_accounting(response, telemetry)
    @events << {
      type: 'model_round', round: @rounds, provider: response.provider, model: response.model,
      finish_reason: response.finish_reason, tool_call_count: response.tool_calls.size,
      duration_ms: elapsed_ms(round_started), usage: response.usage,
      wire_bytes: telemetry[:wire_bytes], estimated_input_tokens: telemetry[:estimated_input_tokens],
      response_contract_bytes: response_bytes
    }.compact
  end

  def record_tool_result(tool:, arguments:, result:, started:, matches: nil)
    event = {
      type: 'tool_call', round: @rounds, tool: tool,
      argument_keys: arguments.is_a?(Hash) ? arguments.keys.map(&:to_s).sort : [],
      status: result[:ok] == false ? 'error' : 'ok', error: result[:error],
      result_summary: summarize_result(result), duration_ms: elapsed_ms(started)
    }
    counts = match_counts(matches)
    event[:matches] = counts if counts
    @events << event
  end

  def record_tool_rejection(tool:, error_code:, message:, started:)
    @events << {
      type: 'tool_call', round: @rounds, tool: tool, argument_keys: [],
      status: 'rejected', error: error_code, result_summary: message, duration_ms: elapsed_ms(started)
    }
  end

  def record_provider_error(error)
    telemetry = error.telemetry.is_a?(Hash) ? error.telemetry : {}
    classifier = Plugent::Assistant::ProviderErrorClassifier
    @attempts += count_attempts(telemetry)
    @usage_known = false
    record_attempt_bytes(telemetry)
    @events << {
      type: 'provider_error', round: @rounds, error: Plugent::Assistant::PreviewDiagnostics.failure(error.message),
      http_status: telemetry[:http_status],
      stage: classifier.allowlisted_stage(telemetry[:stage]),
      failure_class: classifier.allowlisted_failure_class(telemetry[:failure_class]),
      provider_error_code: classifier.allowlisted_error_code(telemetry[:provider_error_code]),
      wire_bytes: telemetry[:wire_bytes],
      estimated_input_tokens: telemetry[:estimated_input_tokens]
    }.compact
  end

  # Counts serialized contracts, not model tokens or provider framing. No prose leaves this method.
  def record_request(request)
    messages = request.messages.map(&:to_h)
    tools = request.tools.map(&:to_h)
    @current_request_bytes = JSON.generate(messages: messages, tools: tools).bytesize
    @events << {
      type: 'request_prepared', round: @rounds, request_contract_bytes: @current_request_bytes,
      system_bytes: JSON.generate(messages.select { |message| message[:role] == 'system' }).bytesize,
      tool_history_bytes: JSON.generate(messages.select { |message| message[:role] == 'tool' || message[:tool_calls].present? }).bytesize,
      tool_definitions_bytes: JSON.generate(tools).bytesize
    }
  end

  def record_budget_reservation(micro_bdt)
    @reserved_micro_bdt += micro_bdt.to_i
  end

  def record_fallback(intent)
    return unless Plugent::Assistant::FailureFallback::INTENTS.include?(intent)

    @events << { type: 'fallback', intent: intent, classification_source: 'buyer_text_rule', fallback_version: 1 }
  end

  def record_budget_rejection(reason_code)
    @events << { type: 'budget_rejected', round: @rounds, reason_code: reason_code }
  end

  def to_h
    {
      provider: @provider,
      model: @model,
      rounds: @rounds,
      attempts: @attempts,
      tool_calls: @tool_calls,
      duration_ms: elapsed_ms(@started),
      reserved_micro_bdt: @reserved_micro_bdt,
      usage: @usage_known ? @usage.dup : nil,
      serialized_bytes: { request_contract: @request_bytes, successful_response_contract: @response_bytes },
      events: @events.dup
    }
  end

  private

  def initialize_accounting
    @usage = { input_tokens: 0, output_tokens: 0, thinking_tokens: 0, cached_input_tokens: nil }
    @usage_known = true
    @request_bytes = @response_bytes = @reserved_micro_bdt = 0
    @current_request_bytes = nil
  end

  def record_response_accounting(response, telemetry)
    @attempts += count_attempts(telemetry)
    # Router usage covers the final attempt only; earlier failures remain unmeasured.
    @usage_known &&= count_attempts(telemetry) == 1 && usage_complete?(response.usage)
    accumulate_usage(response.usage)
    record_attempt_bytes(telemetry)
    bytes = JSON.generate(content: response.content, tool_calls: response.tool_calls.map(&:to_h)).bytesize
    @response_bytes += bytes
    bytes
  end

  def record_attempt_bytes(telemetry)
    @request_bytes += @current_request_bytes * count_attempts(telemetry) if @current_request_bytes
  end

  def count_attempts(telemetry)
    attempts = telemetry[:attempts]
    attempts.is_a?(Array) && attempts.any? ? attempts.size : 1
  end

  def accumulate_usage(usage)
    return unless usage.is_a?(Hash)

    %i[input_tokens output_tokens thinking_tokens].each do |key|
      @usage[key] += usage[key] if usage[key].is_a?(Integer)
    end
    # Stays nil until a provider reports cached tokens, so "not reported" differs from zero.
    cached = usage[:cached_input_tokens]
    @usage[:cached_input_tokens] = @usage[:cached_input_tokens].to_i + cached if cached.is_a?(Integer)
  end

  # Counts only: how many returned rows each search method found. No text, ids or scores.
  def match_counts(matches)
    return unless matches.is_a?(Hash)

    Plugent::Assistant::Tools::SearchText::MATCH_KINDS.index_with do |kind|
      value = matches[kind]
      value if value.is_a?(Integer) && value.between?(0, 1_000)
    end.compact
  end

  def usage_complete?(usage)
    usage.is_a?(Hash) && %i[input_tokens output_tokens thinking_tokens].all? do |key|
      usage[key].is_a?(Integer) && usage[key] >= 0
    end
  end

  def summarize_result(result)
    return result[:error].to_s if result[:ok] == false

    data = result[:data]
    return "items=#{data.size}" if data.is_a?(Array)
    return "keys=#{data.keys.first(6).join(',')}" if data.is_a?(Hash)

    'ok'
  end

  def elapsed_ms(from)
    ((@clock.call - from) * 1000).round
  end

  def canonical_structure(value)
    return value.keys.sort.index_with { |key| canonical_structure(value[key]) } if value.is_a?(Hash)
    return value.map { |item| canonical_structure(item) } if value.is_a?(Array)

    value
  end
end
