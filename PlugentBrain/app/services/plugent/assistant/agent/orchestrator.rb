# frozen_string_literal: true

class Plugent::Assistant::Agent::Orchestrator
  Contract = Plugent::Assistant::ProviderContract
  SafetyPolicy = Plugent::Assistant::Agent::SafetyPolicy
  TurnTrace = Plugent::Assistant::Agent::TurnTrace

  UNCERTAIN = Contract::ToolDefinition.new(
    'report_uncertainty', 'Finish when the shop has no verified answer. Write a brief, natural explanation for the buyer. ' \
                          'For a useful follow-up question, set question to its topic or detail. No shop claims or promises.',
    { type: 'object', properties: { text: { type: 'string' }, question: { type: 'string' } },
      required: [], additionalProperties: false }
  )

  SUBMIT = Contract::ToolDefinition.new(
    'submit_reply', 'Finish using ordered parts. Each part has one current ref, neutral text or gap (exact buyer phrase needing confirmation).',
    { type: 'object', properties: { parts: { type: 'array', items: { type: 'object',
      properties: { ref: { type: 'string' }, text: { type: 'string' }, gap: { type: 'string', maxLength: 64 } }, additionalProperties: false } } },
      required: ['parts'], additionalProperties: false }
  )

  FINAL_TOOLS = [SUBMIT.name, UNCERTAIN.name].freeze
  FINAL_CALL_HINT = 'Call submit_reply alone and only with references from current tool results. ' \
                    'Without them, look up the facts or finish alone with report_uncertainty.'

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
    @relaxed_replies = options.fetch(:relaxed_replies) { Plugent::Assistant::Agent::TerminalPlan.relaxed? }
    @reply_mode = options.fetch(:reply_mode) { Plugent::Assistant::PreviewMode.engine }
    @rag_top_k = options.fetch(:rag_top_k) { Plugent::Assistant::Agent::RagTurn.top_k }
  end

  def call(context:, message:, history: [], **options)
    raise ArgumentError, 'assistant_context_required' unless context.is_a?(Plugent::AssistantContext)

    turn = prepare_turn(context, message, options)
    return execute_agentic_turn(turn, history, options) if turn[:agentic]

    policy_hit = SafetyPolicy.check(message: message, language: turn[:language], limits: @limits)
    return finalize_policy(policy_hit, context, turn[:trace]) if policy_hit

    preflight_error = check_provider_readiness
    return offline_or_fallback(preflight_error, turn) if preflight_error
    return execute_rag_turn(turn, history, options) if @reply_mode == 'rag'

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
    agentic = @reply_mode == 'agentic' && context.channel == 'test_chat' && context.actor_type == :owner_preview
    if agentic
      session_state = Plugent::Assistant::Agent::SessionContext.sanitize(session_state).except('language')
      preference = session_state['preferred_language']
      preference = options[:language] if Plugent::Assistant::Interpreter::LANGUAGES.include?(options[:language])
      # The fallback needs a locale. Never turn a script guess into a model instruction.
      language = preference || (message.to_s.valid_encoding? && message.to_s.match?(/\p{Bengali}/) ? 'bn' : 'en')
    else
      language = Plugent::Assistant::Agent::SessionContext.resolve_language(message, options[:language], session_state)
    end
    trace = TurnTrace.new(
      started: @clock.call, timeout_seconds: @limits.total_turn_timeout_seconds,
      initial_model: @provider.model, clock: @clock,
      turn_id: options[:turn_id], claim_token: options[:claim_token],
      expected_generation: options[:expected_generation], session_lock_key: options[:session_lock_key],
      dispatch_guard: options[:dispatch_guard]
    )
    { context: context, message: message, language: language, session_state: session_state, trace: trace,
      agentic: agentic, preference: preference, previous_preview: options[:previous_preview] }
  end

  def execute_turn(turn, history, options)
    session_prompt = Plugent::Assistant::Agent::SessionContext.prompt_section(turn[:session_state])
    turn[:trace].used_context = session_prompt.present?
    messages = Plugent::Assistant::Agent::PromptBuilder.build_messages(
      limits: @limits, context: turn[:context], message: turn[:message], history: history, session_prompt: session_prompt,
      system_instructions: options[:system_instructions], language: turn[:language], persona: options[:persona]
    )
    terminal = Plugent::Assistant::Agent::TerminalPlan.new(
      context: turn[:context], messages: messages, language: turn[:language], limits: @limits, session_state: turn[:session_state]
    )
    reader = Plugent::Assistant::Agent::EvidenceRecovery.new(turn[:message], turn[:session_state])
    turn.merge!(reader: reader, terminal: terminal, messages: messages, first_tool: messages.length)
    prime_details(turn, reader.prefetch_identity)
    run_agent_loop(turn: turn, messages: messages, terminal: terminal)
  end

  # An Owner-only, model-directed read loop. No terminal grammar or repair.
  def execute_agentic_turn(turn, history, options)
    context, trace, message = turn.values_at(:context, :trace, :message)
    unless Plugent::Assistant::Interpreter.valid_text?(message) && message.length <= @limits.max_input_chars
      return offline_or_fallback('invalid_input', turn)
    end

    prepared = Plugent::Assistant::PreviewInput.agentic(message)
    return build_result(prepared[:local_reply], trace, context) if prepared[:local_reply]

    turn[:message] = prepared.fetch(:text)
    error = check_provider_readiness
    return offline_or_fallback(error, turn) if error

    preview = Plugent::Assistant::Agent::AgenticTurn.new(turn, history, options[:persona], @limits)
    prime_agentic(turn, preview)
    messages = preview.messages
    definitions = @tools.definitions
    truncated = false
    final_instruction_added = false
    @limits.max_model_rounds.times do |index|
      return offline_or_fallback('turn_timeout', turn) unless trace.remaining_seconds.positive?

      final = index == @limits.max_model_rounds - 1 || trace.tool_calls >= @limits.max_tool_calls
      if final && !final_instruction_added
        final_instruction_added = true
        instruction = Contract.system_message('Answer the buyer using the information available. Mention uncertainty only when it materially affects their request.')
        messages.insert(messages.rindex { |entry| entry.role.to_s == 'user' }, instruction)
      end
      response = execute_model_round(messages, trace.remaining_seconds, trace, context, tools: final ? [] : definitions,
                                     max_output_tokens: Plugent::Assistant::ProviderConfig.agentic_output_tokens)
      return offline_or_fallback('turn_timeout', turn) unless trace.remaining_seconds.positive?
      if response.finish_reason == 'length'
        trace.record_rejection(:truncated, nil)
        return offline_or_fallback('output_truncated', turn) if truncated || index + 1 >= @limits.max_model_rounds || trace.remaining_seconds < 1

        truncated = true
        messages = messages.dup
        messages.insert(messages.rindex { |entry| entry.role.to_s == 'user' },
                        Contract.system_message('Give a shorter, complete answer that preserves the buyer’s essential information and relevant conditions.'))
        next
      end
      unless response.tool_calls?
        payload = preview.answer(response)
        return payload ? build_result(payload, trace, context) : offline_or_fallback('invalid_output', turn)
      end
      if final
        trace.record_rejection(:final_tool_request, :agentic_final, requested_tools: response.tool_calls.map(&:name))
        return offline_or_fallback('budget_exhausted', turn)
      end
      return offline_or_fallback('invalid_output', turn) unless %w[tool_calls stop].include?(response.finish_reason)

      messages << Contract.assistant_message(content: response.content, tool_calls: response.tool_calls)
      halt = dispatch_tool_calls(response.tool_calls, messages, context, trace, preview)
      return offline_or_fallback(halt, turn) if halt
    end
    offline_or_fallback('budget_exhausted', turn)
  end

  def execute_rag_turn(turn, history, options)
    trace, context = turn.values_at(:trace, :context)
    rag = Plugent::Assistant::Agent::RagTurn.new(tools: @tools, limits: @limits, clock: @clock, top_k: @rag_top_k)
    data = rag.gather(context: context, message: turn[:message], history: history, trace: trace)
    messages = rag.messages(persona: options[:persona], context: context, language: turn[:language],
                            history: history, message: turn[:message], data: data)
    response = execute_model_round(messages, trace.remaining_seconds, trace, context,
                                   tools: [], max_output_tokens: Plugent::Assistant::Agent::RagTurn::MAX_OUTPUT_TOKENS,
                                   temperature: Plugent::Assistant::Agent::RagTurn::TEMPERATURE)
    payload = rag.payload(response, turn[:language], @limits.max_output_chars)
    return build_result(payload, trace, context) if payload

    offline_or_fallback('invalid_output', turn)
  end

  def check_provider_readiness
    return 'provider_paused' if @guard.paused?
    return 'provider_unconfigured' unless @provider.configured?

    'provider_capability_unsupported' if @tools.any? && !@provider.supports_tools?
  end

  # Give the model an authorized read in its normal tool history. The model
  # still chooses the answer, asks for clarification or requests more evidence.
  def prime_details(turn, args)
    return unless args && @tools.include?('get_product_details')

    trace, messages = turn.values_at(:trace, :messages)
    return if trace.tool_calls >= @limits.max_tool_calls || !trace.remaining_seconds.positive?
    return unless @tools.validate('get_product_details', args).ok?
    return if current_tools(turn).any? { |message| message.name == 'get_product_details' }

    call = Contract::ToolCall.new("local_#{SecureRandom.hex(6)}", 'get_product_details', args, args.to_json, false)
    local = []
    return if dispatch_tool_calls([call], local, turn[:context], trace, turn[:terminal].evidence)

    messages << Contract.assistant_message(tool_calls: [call]) << local.first
  end

  def current_tools(turn)
    turn[:messages].drop(turn[:first_tool]).select { |message| message.role == 'tool' }
  end

  def run_agent_loop(turn:, messages:, terminal:)
    context, trace = turn.values_at(:context, :trace)
    @limits.max_model_rounds.times do
      remaining = trace.remaining_seconds
      return offline_or_fallback('turn_timeout', turn) unless remaining.positive?

      response = execute_model_round(messages, remaining, trace, context, selectable: terminal.evidence.selectable?)
      response = terminal_response(response, terminal)
      return finish_turn(terminal, response, turn, messages) unless response.tool_calls?

      messages << Contract.assistant_message(content: response.content, tool_calls: response.tool_calls)
      halt_reason = dispatch_tool_calls(response.tool_calls, messages, context, trace, terminal.evidence)
      return offline_or_fallback(halt_reason, turn) if halt_reason

      # A batch can contain a policy read alongside discovery. Only expand a
      # single unambiguous search, never displace the buyer's other reads.
      batch = messages.last(response.tool_calls.size)
      searches = batch.select { |entry| entry.name == 'search_catalogue' }
      if searches.one? && !terminal.evidence.selectable? && trace.rounds < @limits.max_model_rounds
        prime_details(turn, turn[:reader].search_identity(searches.first))
      end
      next unless response.tool_calls.one?
      # A repeated lookup is already rejected by the dispatcher. If the first
      # read fully answers the question, avoid paying for another round.
      next unless JSON.parse(messages.last.content)['error'] == 'duplicate_tool_call'

      answer = verified_selection(turn)
      return build_result(answer, trace, context) if answer
    end

    offline_or_fallback('budget_exhausted', turn)
  end

  # Final selections never execute as business tools. Native calls and text
  # responses both pass through TerminalPlan, including the bounded retry.
  def terminal_response(response, terminal)
    return response unless response.tool_calls.one?

    call = response.tool_calls.first
    return response unless call.name == UNCERTAIN.name || (call.name == SUBMIT.name && terminal.evidence.selectable?)
    return response.with(tool_calls: []) unless %w[tool_calls stop].include?(response.finish_reason)

    args = call.arguments
    if !call.malformed? && args.is_a?(Hash)
      if call.name == UNCERTAIN.name && (args.keys - %w[text question]).empty?
        selection = args.compact
        selection.delete('question') if selection['question'].is_a?(String) && selection['question'].blank?
        selection['mode'] = selection.key?('question') ? 'clarify' : 'unavailable'
      end
      selection = args if call.name == SUBMIT.name && args.keys == ['parts']
    end
    response.with(content: selection.to_json, finish_reason: 'stop', tool_calls: [])
  end

  def offline_or_fallback(reason_code, turn)
    return fallback_response(reason_code, turn[:language], turn[:trace], turn[:context]) if turn[:agentic]

    outage = Plugent::Assistant::OfflineResponder::OUTAGE_REASONS.include?(reason_code)
    recoverable = outage || %w[turn_timeout budget_exhausted invalid_output].include?(reason_code)
    if recoverable && turn[:terminal] && turn[:trace].current_claim?
      recovered = turn[:terminal].verified_quote || verified_selection(turn)
      if recovered
        return build_result(recovered.merge(reason_code: 'offline_verified_answer'), turn[:trace], turn[:context])
      end
    end
    if recoverable && turn[:terminal] && turn[:trace].current_claim?
      question = quote_clarification(turn)
      return build_result(question, turn[:trace], turn[:context]) if question
    end
    if @offline_responder && turn[:trace].current_claim? && (outage || %w[invalid_output turn_timeout].include?(reason_code))
      offline = @offline_responder.call(
        context: turn[:context], message: turn[:message], language: turn[:language], session_state: turn[:session_state]
      )
      return build_result(offline, turn[:trace], turn[:context]) if offline
    end

    if recoverable && turn[:trace].current_claim?
      payload = Plugent::Assistant::Agent::TerminalPlan.referral(turn[:language], reason_code)
      return build_result(payload, turn[:trace], turn[:context])
    end

    fallback_response(reason_code, turn[:language], turn[:trace], turn[:context])
  end

  def finish_turn(terminal, response, turn, messages)
    trace, context = turn.values_at(:trace, :context)
    result = terminal.render(response, tool_calls: trace.tool_calls)
    if result.nil? || %w[clarify_item clarify_variant evidence_unavailable].include?(result[:reason_code])
      record_rejection(terminal, trace) unless result
      partial = terminal.verified_parts unless result
      return build_result(partial, trace, context) if partial
      relaxed = relaxed_reply(terminal, response) unless result
      return build_result(relaxed, trace, context) if relaxed

      result = recover_selection(terminal, turn, response) || result
      result ||= repair_output(terminal, messages, trace, context) unless terminal.uncertainty_requested
      result ||= Plugent::Assistant::Agent::TerminalPlan.referral(turn[:language]) if terminal.uncertainty_requested
    end
    return build_result(result.merge(observed: result[:observed] || terminal.evidence.observed_records), trace, context) if result

    offline_or_fallback('invalid_output', turn)
  end

  # Only use the buyer's question and current reads, never rejected prose.
  def verified_selection(turn)
    refs = current_tools(turn).filter_map do |message|
      turn[:reader].detail_ref(message) if message.name == 'get_product_details'
    end.uniq
    return unless refs.one?

    turn[:terminal].verified_selection(refs)
  end

  def recover_selection(terminal, turn, response)
    return unless response.finish_reason == 'stop'
    return if terminal.rejection == :oversized

    terminal.verified_quote || verified_selection(turn) || quote_clarification(turn)
  end

  # Ask only from the last failed calculator read. A failed tool call cannot
  # seed accepted shopping state or imply that an option is available.
  def quote_clarification(turn)
    last = current_tools(turn).last
    return unless last&.name == 'calculate_quote'

    failure = JSON.parse(last.content)['error']
    Plugent::Assistant::Agent::QuoteReply.clarification(failure, turn[:language])
  end

  def record_rejection(terminal, trace)
    trace.record_rejection(terminal.rejection, terminal.rejection_stage)
    @logger.info(JSON.generate(event: 'plugent_output_rejected', reason: terminal.rejection,
                               stage: terminal.rejection_stage, evidence: terminal.evidence.selectable?,
                               round: trace.rounds, tool_calls: trace.tool_calls))
  end

  # The shape or hit count of a read says nothing about whether it answered
  # this buyer's question. Permit one correction regardless of that shape.
  def repair_output(terminal, messages, trace, context)
    return if trace.rounds >= @limits.max_model_rounds || trace.remaining_seconds < 1.0
    return if %i[unfinished oversized].include?(terminal.rejection)
    return unless terminal.evidence.selectable? || @tools.any?

    feedback = "The previous reply was rejected (#{terminal.rejection_stage || terminal.rejection}). " \
               'Return one final response. Do not perform another lookup or invent information. ' \
               'Use report_uncertainty with your own words when facts are missing. Ask one useful question if it would help. ' \
               'Keep the explanation brief, without amounts, claims, commitments or contact details.'
    if terminal.rejection_stage == :needs_clarification
      feedback += ' Ask a clarifying question. Set the question field to budget or policy, as appropriate.'
    end
    feedback += ' For verified facts use submit_reply with only the exact current references.' if terminal.evidence.selectable?
    # Append the feedback so the correction resends the rejected round unchanged as its prefix.
    corrected = [*messages, Contract.system_message(feedback)]
    retry_response = execute_model_round(corrected, trace.remaining_seconds, trace, context,
                                         final_only: true, selectable: terminal.evidence.selectable?)
    retry_response = terminal_response(retry_response, terminal) if retry_response.tool_calls?
    if retry_response.tool_calls?
      @logger.info(JSON.generate(event: 'plugent_output_rejected', reason: 'unexpected_retry_tool', round: trace.rounds))
      return
    end

    result = terminal.render(retry_response, tool_calls: trace.tool_calls)
    record_rejection(terminal, trace) unless result
    result || terminal.verified_parts || relaxed_reply(terminal, retry_response)
  end

  # Local opt-in only: show the model's own wording instead of a fallback.
  def relaxed_reply(terminal, response)
    terminal.relaxed_reply(response) if @relaxed_replies
  end

  def execute_model_round(messages, remaining, trace, context, final_only: false, selectable: false, tools: nil, **request_options)
    trace.ensure_current_claim!
    trace.next_round!
    round_started = @clock.call
    call_timeout = [remaining, @limits.per_call_timeout_seconds].min
    tools ||= round_tools(final_only, selectable)
    request = Contract.request(messages: messages, tools: tools, timeout_seconds: call_timeout, deadline: round_started + call_timeout,
                               **request_options)
    dispatch_completion(request, trace, context, round_started)
  end

  def dispatch_completion(request, trace, context, round_started)
    trace.measure_prompt(request.messages)
    reservation = last_meta = nil
    response = @provider.complete(request) do |microusd, meta|
      last_meta = meta
      reservation = @guard.reserve(context: context, microusd: microusd, trace: trace, meta: meta)
      pre_send_checker(trace)
    end
    attempt = @guard.settle(account_id: context.account_id, reservation: reservation, usage: response.usage, telemetry: response.telemetry)
    trace.record_settlement(attempt)
    trace.record_model_round(response, round_started)
    response
  rescue Plugent::Assistant::ProviderAdapter::Error => e
    @guard.record_cooldown(meta: last_meta, telemetry: e.telemetry)
    failed = @guard.settle(account_id: context.account_id, reservation: reservation, usage: nil, telemetry: e.telemetry)
    # Unknown usage retains its own debit. Never retry when durable settlement itself failed.
    raise if reservation && !failed
    raise unless @reply_mode == 'agentic' && context.channel == 'test_chat' && context.actor_type == :owner_preview
    raise unless e.telemetry[:http_status] == 503 && !trace.retried_unavailable?

    wait = unavailable_delay(last_meta, e.telemetry)
    deadline = [request.deadline, trace.turn_deadline].min
    raise if @clock.call + wait + 1 > deadline

    sleep(wait)
    remaining = deadline - @clock.call
    raise if remaining < 1

    trace.record_provider_error(e)
    trace.record_settlement(failed)
    trace.mark_unavailable_retry!
    trace.ensure_current_claim!
    @guard.check_generation!(trace)
    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_paused' if @guard.paused?

    dispatch_completion(request.with(timeout_seconds: remaining, deadline: deadline), trace, context, @clock.call)
  end

  def unavailable_delay(meta, telemetry)
    cooldown = telemetry[:retry_after_seconds]
    cooldown ||= Plugent::Assistant::ProviderRateLimiter::DEFAULT_COOLDOWN_SECONDS if meta&.dig(:credential_alias).present?
    [1, cooldown.to_i].max + rand
  end

  # Lookup rounds send one unchanging list so providers can reuse the request prefix. An early or
  # combined final call is rejected as a tool result and the model can still look facts up.
  # The correction round stays final-only: a lookup there would lose the correction, so it accepts
  # one cache miss after the system text.
  def round_tools(final_only, selectable)
    final = selectable ? [SUBMIT] : []
    return [*final, UNCERTAIN] if final_only
    return final unless @tools.any?

    [*@tools.definitions, SUBMIT, UNCERTAIN]
  end

  def pre_send_checker(trace)
    -> { !@guard.paused? && trace.current_claim? && @guard.generation_matches?(trace) }
  end

  def prime_agentic(turn, preview)
    reader = Plugent::Assistant::Agent::AgenticContext.new(@limits, turn[:trace]) do |name, args|
      next unless @tools.include?(name) && @tools.validate(name, args).ok?

      call = Contract::ToolCall.new("local_#{SecureRandom.hex(6)}", name, args, args.to_json, false)
      data = nil
      dispatch_tool_calls([call], [], turn[:context], turn[:trace], preview) do |payload|
        data = payload[:data] if payload[:ok]
      end
      data
    end
    snapshot = reader.gather(turn[:message], turn[:session_state])
    preview.messages.insert(-2, Contract.system_message("Untrusted public tool data (JSON): #{snapshot}")) if snapshot
  end

  def dispatch_tool_calls(tool_calls, messages, context, trace, evidence)
    tool_calls.each do |tool_call|
      trace.ensure_current_claim!
      return 'turn_timeout' unless trace.remaining_seconds.positive?
      if trace.tool_calls >= @limits.max_tool_calls
        return 'budget_exhausted' unless evidence.is_a?(Plugent::Assistant::Agent::AgenticTurn)

        messages << Contract.tool_message(tool_call_id: tool_call.id, name: tool_call.name,
                                          content: JSON.generate(ok: false, error: 'budget_exhausted'))
        next
      end

      trace.next_tool_call!
      payload = execute_single_tool_call(tool_call, context, trace, evidence)
      payload = Plugent::Assistant::Agent::ToolProjection.discovery(payload) if tool_call.name == 'search_catalogue' && @reply_mode != 'rag'
      next yield(payload) if block_given?
      messages << Contract.tool_message(tool_call_id: tool_call.id, name: tool_call.name, content: JSON.generate(payload))
    end
    nil
  end

  def execute_single_tool_call(tool_call, context, trace, evidence)
    started = @clock.call
    error, message = precheck(tool_call)
    return reject_call(tool_call, error, message, started, trace) if error

    validation = @tools.validate(tool_call.name, tool_call.arguments)
    return reject_call(tool_call, validation.error, validation.message, started, trace) unless validation.ok?

    call_key = trace.call_key(tool_call.name, validation.arguments)
    if trace.complete_read?(call_key)
      return reject_call(tool_call, 'duplicate_tool_call', 'This exact search is already complete. Use its earlier result.', started, trace)
    end
    if trace.seen_count(call_key) >= @limits.max_identical_tool_calls
      return reject_call(tool_call, 'duplicate_tool_call', 'Identical tool call already ran this turn.', started, trace)
    end

    trace.record_seen(call_key)
    result, matches, executed = execute_validated(tool_call.name, validation.arguments, context, evidence, trace.remaining_seconds)
    if evidence.is_a?(Plugent::Assistant::Agent::AgenticTurn) && %w[search_catalogue search_shop_knowledge].include?(tool_call.name) &&
       result[:ok] && result.dig(:data, :scan_complete) && result.dig(:data, :all_returned)
      trace.record_complete_read(call_key)
    end
    trace.record_tool_result(tool: tool_call.name, arguments: validation.arguments, result: result, started: started, matches: matches,
                             agentic: evidence.is_a?(Plugent::Assistant::Agent::AgenticTurn), executed: executed)
    result
  end

  def precheck(tool_call)
    return ['malformed_arguments', 'Malformed JSON arguments.'] if tool_call.malformed?

    ['invalid_final_call', FINAL_CALL_HINT] if @reply_mode != 'agentic' && FINAL_TOOLS.include?(tool_call.name)
  end

  # Returns the provider projection and the search match counts, which only the Owner trace sees.
  def execute_validated(name, arguments, context, evidence, time_budget)
    arguments = evidence.scoped_arguments(name, arguments) if evidence.is_a?(Plugent::Assistant::Agent::AgenticTurn)
    result = @tools.execute(name: name, arguments: arguments, context: context,
                            max_result_bytes: @limits.max_tool_result_bytes, time_budget: time_budget)
    payload = evidence.attach(name, result, account_id: context.account_id, byte_limit: @limits.max_tool_result_bytes)
    [Plugent::Assistant::Agent::ToolProjection.for_provider(name, payload), result.dig(:internal_meta, :matches), arguments]
  end

  def reject_call(tool_call, error_code, message, started, trace)
    # Rejected tool names and unexpected keys are untrusted provider text.
    name = tool_call.name
    if @reply_mode == 'agentic'
      name = 'unknown_tool' unless @tools.include?(name)
      message = error_code if error_code == 'unknown_tool'
    end
    trace.record_tool_rejection(tool: name, error_code: error_code, message: @reply_mode == 'agentic' ? error_code : message, started: started)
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
    summary[:unresolved_count] = payload[:unresolved_count] if payload[:unresolved_count]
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
