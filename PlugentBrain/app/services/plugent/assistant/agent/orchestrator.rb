# frozen_string_literal: true

class Plugent::Assistant::Agent::Orchestrator
  Contract = Plugent::Assistant::ProviderContract
  SafetyPolicy = Plugent::Assistant::Agent::SafetyPolicy
  TurnTrace = Plugent::Assistant::Agent::TurnTrace

  SUBMIT = Contract::ToolDefinition.new(
    'submit_reply', 'Finish using ordered parts. Each part has one current ref or one neutral text, never both.',
    { type: 'object', properties: { parts: { type: 'array', items: { type: 'object',
      properties: { ref: { type: 'string' }, text: { type: 'string' } }, additionalProperties: false } } },
      required: ['parts'], additionalProperties: false }
  )

  def initialize(provider: Plugent::Assistant::ProviderRouter.for_agent,
                 tools: Plugent::Assistant::Agent::ToolRegistry.new,
                 limits: Plugent::Assistant::Agent::Limits.from_env,
                 budget: Plugent::Assistant::ReplyBudget.new, **options)
    @provider = provider
    @tools = tools
    @limits = limits
    @guard = Plugent::Assistant::Agent::BudgetGuard.new(
      budget: budget, rate_limiter: options.fetch(:rate_limiter, Plugent::Assistant::ProviderRateLimiter.new)
    )
    @offline_responder = options.fetch(:offline_responder, Plugent::Assistant::OfflineResponder.new)
    @logger = options.fetch(:logger, Rails.logger)
    @clock = options.fetch(:clock, -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
  end

  def call(context:, message:, history: [], **options)
    raise ArgumentError, 'assistant_context_required' unless context.is_a?(Plugent::AssistantContext)

    turn = prepare_turn(context, message, options)
    policy_hit = SafetyPolicy.check(message: message, language: turn[:language], limits: @limits)
    return finalize_policy(policy_hit, context, turn[:trace]) if policy_hit

    preflight_error = check_provider_readiness
    return offline_or_fallback(preflight_error, turn) if preflight_error

    execute_turn(turn, history, options)
  rescue Plugent::Assistant::ReplyBudget::Rejected => e
    turn[:trace].record_budget_rejection(e.message)
    offline_or_fallback(e.message, turn)
  rescue Plugent::Assistant::ProviderAdapter::Error => e
    turn[:trace].record_provider_error(e)
    offline_or_fallback(e.message, turn)
  end

  private

  def prepare_turn(context, message, options)
    session_state = options[:session_state]
    language = Plugent::Assistant::Agent::SessionContext.resolve_language(message, options[:language], session_state)
    trace = TurnTrace.new(
      started: @clock.call, timeout_seconds: @limits.total_turn_timeout_seconds,
      initial_model: @provider.model, clock: @clock,
      turn_id: options[:turn_id], claim_token: options[:claim_token],
      expected_generation: options[:expected_generation], session_lock_key: options[:session_lock_key],
      dispatch_guard: options[:dispatch_guard]
    )
    { context: context, message: message, language: language, session_state: session_state, trace: trace }
  end

  def execute_turn(turn, history, options)
    messages = Plugent::Assistant::Agent::PromptBuilder.build_messages(
      limits: @limits, context: turn[:context], message: turn[:message], history: history, session_state: turn[:session_state],
      system_instructions: options[:system_instructions], language: turn[:language], persona: options[:persona]
    )
    terminal = Plugent::Assistant::Agent::TerminalPlan.new(
      context: turn[:context], messages: messages, language: turn[:language], limits: @limits, session_state: turn[:session_state]
    )
    run_agent_loop(turn: turn, messages: messages, terminal: terminal)
  end

  def check_provider_readiness
    return 'provider_paused' if @guard.paused?
    return 'provider_unconfigured' unless @provider.configured?

    'provider_capability_unsupported' if @tools.any? && !@provider.supports_tools?
  end

  def run_agent_loop(turn:, messages:, terminal:)
    context, language, trace = turn.values_at(:context, :language, :trace)
    @limits.max_model_rounds.times do
      remaining = trace.remaining_seconds
      return fallback_response('turn_timeout', language, trace, context) unless remaining.positive?

      response = execute_model_round(messages, remaining, trace, context, selectable: terminal.evidence.selectable?)
      if terminal.evidence.selectable? && response.tool_calls.one? && response.tool_calls.first.name == SUBMIT.name
        call = response.tool_calls.first
        completed = %w[tool_calls stop].include?(response.finish_reason)
        selection = call.arguments if completed && !call.malformed? && call.arguments.is_a?(Hash) && call.arguments.keys == ['parts']
        response = response.with(content: selection.to_json, finish_reason: 'stop', tool_calls: [])
      end
      return finish_turn(terminal, response, turn, messages) unless response.tool_calls?

      messages << Contract.assistant_message(content: response.content, tool_calls: response.tool_calls)
      halt_reason = dispatch_tool_calls(response.tool_calls, messages, context, trace, terminal.evidence)
      return fallback_response(halt_reason, language, trace, context) if halt_reason
    end

    fallback_response('budget_exhausted', language, trace, context)
  end

  def offline_or_fallback(reason_code, turn)
    if @offline_responder && Plugent::Assistant::OfflineResponder::OUTAGE_REASONS.include?(reason_code)
      offline = @offline_responder.call(
        context: turn[:context], message: turn[:message], language: turn[:language], session_state: turn[:session_state]
      )
      return build_result(offline, turn[:trace], turn[:context]) if offline
    end

    fallback_response(reason_code, turn[:language], turn[:trace], turn[:context])
  end

  def finish_turn(terminal, response, turn, messages)
    trace, language, context = turn.values_at(:trace, :language, :context)
    result = terminal.render(response, tool_calls: trace.tool_calls)
    if result.nil? || %w[clarify_item clarify_variant evidence_unavailable].include?(result[:reason_code])
      record_rejection(terminal, trace) unless result
      result = recover_selection(terminal, messages, turn, response) || result
      result ||= repair_output(terminal, messages, trace, context)
    end
    return build_result(result.merge(observed: result[:observed] || terminal.evidence.observed_records), trace, context) if result

    fallback_response('invalid_output', language, trace, context)
  end

  # Only use the buyer's question and current reads, never rejected prose.
  def recover_selection(terminal, messages, turn, response)
    return unless response.finish_reason == 'stop'
    return if %i[empty oversized].include?(terminal.rejection)

    context, trace = turn.values_at(:context, :trace)
    reader = Plugent::Assistant::Agent::EvidenceRecovery.new(turn[:message], turn[:session_state])
    read = ->(calls, local) { dispatch_tool_calls(calls, local, context, trace, terminal.evidence) }
    tools = messages.reverse.take_while { |message| message.role != 'user' }.select { |message| message.role == 'tool' }
    refs = tools.filter_map { |message| reader.detail_ref(message) if message.name == 'get_product_details' }.uniq
    if tools.one? && tools.first.name == 'search_catalogue'
      refs = [reader.search_ref(tools.first, &read)].compact
    elsif tools.empty? && !terminal.rejection
      refs = [reader.clarification_ref(&read)].compact
    end
    return unless refs.one?

    terminal.render(response.with(content: { refs: refs }.to_json), tool_calls: trace.tool_calls)
  end

  def record_rejection(terminal, trace)
    @logger.info(JSON.generate(event: 'plugent_output_rejected', reason: terminal.rejection,
                               round: trace.rounds, tool_calls: trace.tool_calls))
  end

  # One bounded correction with the same reply contract and current evidence.
  def repair_output(terminal, messages, trace, context)
    return if trace.rounds >= @limits.max_model_rounds || !trace.remaining_seconds.positive?
    return unless terminal.evidence.selectable?
    return if %i[empty unfinished].include?(terminal.rejection)

    feedback = "Final reply rejected (#{terminal.rejection}). Use the JSON reply contract above. " \
               'Check the buyer request and current evidence. Put seller facts in refs and keep prose neutral.'
    corrected = [Contract.system_message("#{messages.first.content}\n#{feedback}"), *messages.drop(1)]
    retry_response = execute_model_round(corrected, trace.remaining_seconds, trace, context, final_only: true)
    return if retry_response.tool_calls?

    result = terminal.render(retry_response, tool_calls: trace.tool_calls)
    record_rejection(terminal, trace) unless result
    result
  end

  def execute_model_round(messages, remaining, trace, context, final_only: false, selectable: false)
    trace.ensure_current_claim!
    trace.next_round!
    round_started = @clock.call
    call_timeout = [remaining, @limits.per_call_timeout_seconds].min
    definitions = final_only ? [] : @tools.definitions
    definitions = definitions + [SUBMIT] if selectable
    request = Contract.request(messages: messages, tools: definitions, timeout_seconds: call_timeout, deadline: round_started + call_timeout)
    reservation = last_meta = nil
    response = @provider.complete(request) do |microusd, meta|
      last_meta = meta
      reservation = @guard.reserve(context: context, microusd: microusd, trace: trace, meta: meta)
      pre_send_checker(trace)
    end
    @guard.settle(account_id: context.account_id, reservation: reservation, usage: response.usage, telemetry: response.telemetry)
    trace.record_model_round(response, round_started)
    response
  rescue Plugent::Assistant::ProviderAdapter::Error => e
    @guard.record_cooldown(meta: last_meta, telemetry: e.telemetry)
    @guard.settle(account_id: context.account_id, reservation: reservation, usage: nil, telemetry: e.telemetry)
    raise
  end

  def pre_send_checker(trace)
    -> { !@guard.paused? && trace.current_claim? && @guard.generation_matches?(trace) }
  end

  def dispatch_tool_calls(tool_calls, messages, context, trace, evidence)
    tool_calls.each do |tool_call|
      trace.ensure_current_claim!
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
    payload = evidence.attach(name, result, account_id: context.account_id, byte_limit: @limits.max_tool_result_bytes)
    Plugent::Assistant::Agent::ToolProjection.for_provider(name, payload)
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
    payload.merge(handoff: payload[:handoff], sources: payload.fetch(:sources, []).uniq, trace: summary)
  end
end
