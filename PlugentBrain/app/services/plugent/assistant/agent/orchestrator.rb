# frozen_string_literal: true

class Plugent::Assistant::Agent::Orchestrator
  Contract = Plugent::Assistant::ProviderContract
  SafetyPolicy = Plugent::Assistant::Agent::SafetyPolicy
  TurnTrace = Plugent::Assistant::Agent::TurnTrace

  def initialize(provider: Plugent::Assistant::ProviderRouter.for_agent,
                 tools: Plugent::Assistant::Agent::ToolRegistry.new,
                 limits: Plugent::Assistant::Agent::Limits.from_env,
                 budget: Plugent::Assistant::ReplyBudget.new,
                 **options)
    @provider = provider
    @tools = tools
    @limits = limits
    @budget = budget
    @rate_limiter = options.fetch(:rate_limiter, Plugent::Assistant::ProviderRateLimiter.new)
    @logger = options.fetch(:logger, Rails.logger)
    @clock = options.fetch(:clock, -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
  end

  def call(context:, message:, history: [], **options)
    raise ArgumentError, 'assistant_context_required' unless context.is_a?(Plugent::AssistantContext)

    session_state = options[:session_state]
    resolved_language = Plugent::Assistant::Agent::SessionContext.resolve_language(message, options[:language], session_state)
    trace = build_trace(options[:turn_id], options[:claim_token])
    policy_hit = SafetyPolicy.check(message: message, language: resolved_language, limits: @limits)
    return finalize_policy(policy_hit, context, trace) if policy_hit

    preflight_error = check_provider_readiness
    return fallback_response(preflight_error, resolved_language, trace, context) if preflight_error

    messages = Plugent::Assistant::Agent::PromptBuilder.build_messages(
      limits: @limits, context: context, message: message, history: history, session_state: session_state,
      system_instructions: options[:system_instructions], language: resolved_language, persona: options[:persona]
    )
    terminal = Plugent::Assistant::Agent::TerminalPlan.new(
      context: context, messages: messages, language: resolved_language, limits: @limits, session_state: session_state
    )
    run_agent_loop(context: context, messages: messages, language: resolved_language, trace: trace, terminal: terminal)
  end

  private

  def build_trace(turn_id = nil, claim_token = nil)
    TurnTrace.new(
      started: @clock.call, timeout_seconds: @limits.total_turn_timeout_seconds,
      initial_model: @provider.model, clock: @clock, turn_id: turn_id, claim_token: claim_token
    )
  end

  def check_provider_readiness
    return 'provider_paused' if @rate_limiter&.paused?
    return 'provider_unconfigured' unless @provider.configured?
    return 'provider_capability_unsupported' if @tools.any? && !@provider.supports_tools?

    nil
  end

  def run_agent_loop(context:, messages:, language:, trace:, terminal:)
    @limits.max_model_rounds.times do
      remaining = trace.remaining_seconds
      return fallback_response('turn_timeout', language, trace, context) unless remaining.positive?

      response = execute_model_round(messages, remaining, trace, context)
      return finish_turn(terminal, response, trace, language, context) unless response.tool_calls?

      messages << Contract.assistant_message(content: response.content, tool_calls: response.tool_calls)
      halt_reason = dispatch_tool_calls(response.tool_calls, messages, context, trace, terminal.evidence)
      return fallback_response(halt_reason, language, trace, context) if halt_reason
    end

    fallback_response('budget_exhausted', language, trace, context)
  rescue Plugent::Assistant::ReplyBudget::Rejected => e
    trace.record_budget_rejection(e.message)
    fallback_response(e.message, language, trace, context)
  rescue Plugent::Assistant::ProviderAdapter::Error => e
    trace.record_provider_error(e)
    fallback_response(e.message, language, trace, context)
  end

  def finish_turn(terminal, response, trace, language, context)
    result = terminal.render(response, tool_calls: trace.tool_calls)
    return build_result(result.merge(observed: terminal.evidence.observed_records), trace, context) if result

    fallback_response('invalid_output', language, trace, context)
  end

  def reserve_attempt(context, microusd, trace, meta: {})
    check_rate_limit!(context.account_id, meta)
    micro_bdt = (microusd * Plugent::Assistant::GroundedReply::USD_BDT).ceil
    return reserve_durable_attempt(context, micro_bdt, trace, meta) if @budget.is_a?(Plugent::Assistant::ReplyBudget)

    error = @budget.reserve(context.account_id, micro_bdt)
    raise Plugent::Assistant::ReplyBudget::Rejected, error if error

    trace.record_budget_reservation(micro_bdt)
    nil
  end

  def reserve_durable_attempt(context, micro_bdt, trace, meta)
    merged_meta = (meta || {}).merge(claim_token: trace.claim_token)
    reservation = @budget.reserve_attempt(
      account_id: context.account_id, micro_bdt: micro_bdt, turn_id: trace.turn_id, attempt_no: trace.rounds, meta: merged_meta
    )
    fenced = !@budget.mark_dispatching(account_id: context.account_id, attempt_id: reservation.attempt_id, claim_token: trace.claim_token)
    raise Plugent::Assistant::ReplyBudget::Rejected, 'attempt_fenced' if fenced

    trace.record_budget_reservation(micro_bdt)
    reservation
  end

  def check_rate_limit!(account_id, meta)
    return unless @rate_limiter && meta.is_a?(Hash) && meta[:credential_alias].present?

    estimated_tokens = (meta[:wire_bytes].to_i / 4) + 512
    @rate_limiter.admit!(account_id: account_id, credential_alias: meta[:credential_alias], estimated_tokens: estimated_tokens)
  end

  def execute_model_round(messages, remaining, trace, context)
    trace.next_round!
    round_started = @clock.call
    call_timeout = [remaining, @limits.per_call_timeout_seconds].min
    request = Contract.request(messages: messages, tools: @tools.definitions, timeout_seconds: call_timeout, deadline: round_started + call_timeout)
    reservation = nil
    last_meta = nil
    response = @provider.complete(request) do |microusd, meta|
      last_meta = meta
      reservation = reserve_attempt(context, microusd, trace, meta: meta)
    end
    settle_reservation(context.account_id, reservation, usage: response.usage, telemetry: response.telemetry)
    trace.record_model_round(response, round_started)
    response
  rescue Plugent::Assistant::ProviderAdapter::Error => e
    record_rate_cooldown(last_meta, e.telemetry)
    settle_reservation(context.account_id, reservation, usage: nil, telemetry: e.telemetry)
    raise
  end

  def record_rate_cooldown(meta, telemetry)
    return unless @rate_limiter && meta.is_a?(Hash) && meta[:credential_alias].present?
    return unless [429, 503].include?(telemetry&.dig(:http_status))

    @rate_limiter.record_cooldown(credential_alias: meta[:credential_alias], retry_after_seconds: telemetry[:retry_after_seconds])
  end

  def settle_reservation(account_id, reservation, usage:, telemetry:)
    return unless reservation && @budget.is_a?(Plugent::Assistant::ReplyBudget)

    @budget.settle_attempt(account_id: account_id, attempt_id: reservation.attempt_id, usage: usage, telemetry: telemetry || {})
  end

  def dispatch_tool_calls(tool_calls, messages, context, trace, evidence)
    tool_calls.each do |tool_call|
      return 'turn_timeout' unless trace.remaining_seconds.positive?
      return 'budget_exhausted' if trace.tool_calls >= @limits.max_tool_calls

      trace.next_tool_call!
      payload = execute_single_tool_call(tool_call, context, trace, evidence)
      messages << Contract.tool_message(tool_call_id: tool_call.id, name: tool_call.name, content: JSON.generate(payload))
    end
    nil
  end

  def execute_single_tool_call(tool_call, context, trace, evidence)
    started = @clock.call
    return reject_call(tool_call, 'malformed_arguments', 'Malformed JSON arguments.', started, trace) if tool_call.malformed?

    validation = @tools.validate(tool_call.name, tool_call.arguments)
    return reject_call(tool_call, validation.error, validation.message, started, trace) unless validation.ok?

    call_key = trace.call_key(tool_call.name, validation.arguments)
    if trace.seen_count(call_key) >= @limits.max_identical_tool_calls
      return reject_call(tool_call, 'duplicate_tool_call', 'Identical tool call already ran this turn.', started, trace)
    end

    trace.record_seen(call_key)
    result = execute_validated(tool_call.name, validation.arguments, context, evidence)
    trace.record_tool_result(tool: tool_call.name, arguments: validation.arguments, result: result, started: started)
    result
  end

  def execute_validated(name, arguments, context, evidence)
    result = @tools.execute(name: name, arguments: arguments,
                            context: context, max_result_bytes: @limits.max_tool_result_bytes)
    evidence.attach(name, result, account_id: context.account_id, byte_limit: @limits.max_tool_result_bytes)
  end

  def reject_call(tool_call, error_code, message, started, trace)
    trace.record_tool_rejection(tool: tool_call.name, error_code: error_code, message: message, started: started)
    { ok: false, error: error_code, message: message }
  end

  def finalize_policy(policy_hit, context, trace)
    trace.record_safety_policy(policy_hit.fetch(:reason_code), sources: policy_hit[:sources])
    build_result(policy_hit.slice(:outcome, :reason_code, :language, :reply_text, :handoff), trace, context)
  end

  def fallback_response(reason_code, language, trace, context)
    reason_code = Plugent::Assistant::PreviewDiagnostics.failure(reason_code)
    payload = { outcome: 'safe_fallback', reason_code: reason_code, language: language, reply_text: SafetyPolicy.fallback_reply(language) }
    build_result(payload, trace, context)
  end

  def build_result(payload, trace, context)
    summary = trace.to_h
    diagnostics = Plugent::Assistant::PreviewDiagnostics.trace(summary)
    @logger.info(JSON.generate(
                   event: 'plugent_agent_turn', account_id: context.account_id, channel: context.channel,
                   outcome: payload.fetch(:outcome), reason_code: payload.fetch(:reason_code),
                   provider: diagnostics[:provider], model: diagnostics[:model], rounds: summary[:rounds],
                   tool_calls: summary[:tool_calls], duration_ms: summary[:duration_ms]
                 ))
    payload.merge(handoff: payload[:handoff], sources: payload.fetch(:sources, trace.sources).uniq, trace: summary)
  end
end
