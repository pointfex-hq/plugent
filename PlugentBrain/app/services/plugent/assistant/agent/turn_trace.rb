# frozen_string_literal: true

class Plugent::Assistant::Agent::TurnTrace
  attr_writer :used_context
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
    @complete_reads = Set.new
    @events = []
    @sources = []
    @usage = { cached_input_tokens: nil }
    @usage_incomplete = false
    @reserved_micro_bdt = 0
    @prompt_bytes = 0
    @settlements = []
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

  def seen_count(call_key)
    @seen_calls[call_key]
  end

  def record_seen(call_key)
    @seen_calls[call_key] += 1
  end

  # A prefetched page outside the prompt still costs a read, but the model
  # must be able to request that unseen page once through the normal tools.
  def allow_unshown_read(key)
    @seen_calls.delete(key)
    @complete_reads.delete(key)
  end

  def complete_read?(key)
    @complete_reads.include?(key)
  end

  def record_complete_read(key)
    @complete_reads.add(key)
  end

  def retried_unavailable?
    @retried_unavailable == true
  end

  def mark_unavailable_retry!
    @retried_unavailable = true
  end

  # A transport retry uses another ledger slot, without advancing the dialogue.
  def attempt_number
    @rounds + (retried_unavailable? ? 1 : 0)
  end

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
    @attempts += count_attempts(telemetry)
    accumulate_usage(response.usage)
    @events << {
      type: 'model_round', round: @rounds, provider: response.provider, model: response.model,
      finish_reason: response.finish_reason, tool_call_count: response.tool_calls.size,
      output_chars: (response.content.strip.size if response.respond_to?(:content) && response.content.is_a?(String)),
      duration_ms: elapsed_ms(round_started), usage: response.usage,
      wire_bytes: telemetry[:wire_bytes], estimated_input_tokens: telemetry[:estimated_input_tokens]
    }.compact
  end

  def record_tool_result(tool:, arguments:, result:, started:, matches: nil, agentic: false, executed: nil)
    event = {
      type: 'tool_call', round: @rounds, tool: tool,
      argument_keys: arguments.is_a?(Hash) ? arguments.keys.map(&:to_s).sort : [],
      status: result[:ok] == false ? 'error' : 'ok', error: result[:error],
      result_summary: summarize_result(result), duration_ms: elapsed_ms(started)
    }
    event.merge!(Plugent::Assistant::PreviewDiagnostics.read_status(tool, result)) if agentic
    if agentic && %w[calculate_quote get_delivery_fee].include?(tool)
      event[:location_status] = if executed&.key?('location')
                                  'supplied'
                                elsif arguments.key?('location')
                                  'removed'
                                else
                                  'absent'
                                end
    end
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

  def record_rejection(reason, stage, **details)
    @events << Plugent::Assistant::PreviewDiagnostics.rejection(@rounds, reason, stage, details)
  end

  def record_provider_error(error)
    @usage_incomplete = true
    telemetry = error.telemetry.is_a?(Hash) ? error.telemetry : {}
    classifier = Plugent::Assistant::ProviderErrorClassifier
    @attempts += count_attempts(telemetry)
    @events << {
      type: 'provider_error', round: @rounds, error: error.message,
      http_status: telemetry[:http_status],
      retry_after_seconds: telemetry[:retry_after_seconds],
      stage: classifier.allowlisted_stage(telemetry[:stage]),
      failure_class: classifier.allowlisted_failure_class(telemetry[:failure_class]),
      provider_error_code: classifier.allowlisted_error_code(telemetry[:provider_error_code]),
      wire_bytes: telemetry[:wire_bytes],
      estimated_input_tokens: telemetry[:estimated_input_tokens]
    }.compact
  end

  # Serialized message bytes exclude schema and provider framing. They are
  # neither tokenizer counts nor the provider's total wire size.
  def measure_prompt(messages)
    @prompt_bytes += JSON.generate(messages.map(&:to_h)).bytesize
  end

  def record_settlement(attempt)
    amount = attempt.settled_micro_bdt if attempt.respond_to?(:settled_micro_bdt) && attempt.state == 'settled'
    @settlements << amount
  end

  def record_budget_reservation(micro_bdt)
    @reserved_micro_bdt += micro_bdt.to_i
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
      prompt_bytes: @prompt_bytes,
      settled_micro_bdt: (@settlements.sum if @settlements.any? && @settlements.none?(&:nil?) && @settlements.size == @attempts),
      usage: @usage.dup,
      usage_incomplete: @usage_incomplete,
      used_context: @used_context == true,
      events: @events.dup
    }
  end

  private

  def count_attempts(telemetry)
    attempts = telemetry[:attempts]
    attempts.is_a?(Array) && attempts.any? ? attempts.size : 1
  end

  def accumulate_usage(usage)
    counts = Plugent::Assistant::PreviewDiagnostics.usage(usage) || {}
    @usage_incomplete = true unless counts.key?(:input_tokens) && counts.key?(:output_tokens)
    counts.each { |key, count| @usage[key] = @usage[key].to_i + count }
  end

  # Counts only: how many returned rows each search method found. No text, ids or scores.
  def match_counts(matches)
    return unless matches.is_a?(Hash)

    Plugent::Assistant::Tools::SearchText::MATCH_KINDS.index_with do |kind|
      value = matches[kind]
      value if value.is_a?(Integer) && value.between?(0, 1_000)
    end.compact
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
