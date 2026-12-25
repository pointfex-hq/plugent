# frozen_string_literal: true

class Plugent::Assistant::AgentRuntime
  def initialize(provider: Plugent::Assistant::ProviderRouter.for_agent,
                 tools: Plugent::Assistant::Tools::BusinessTools.default_registry(agentic: Plugent::Assistant::PreviewMode.engine == 'agentic'),
                 memory: Plugent::Assistant::ConversationMemory.new,
                 budget: Plugent::Assistant::ReplyBudget.new,
                 **options)
    @memory = memory
    @rechecker = options.fetch(:rechecker, Plugent::Assistant::Agent::EvidenceRechecker.new)
    @orchestrator = Plugent::Assistant::Agent::Orchestrator.new(
      provider: provider, tools: tools,
      limits: options.fetch(:limits, Plugent::Assistant::Agent::Limits.from_env),
      budget: budget,
      rate_limiter: options.fetch(:rate_limiter, Plugent::Assistant::ProviderRateLimiter.new),
      logger: options.fetch(:logger, Rails.logger)
    )
  end

  def call(context:, session_key:, message:, language: nil, **options)
    raise ArgumentError, 'assistant_context_required' unless context.is_a?(Plugent::AssistantContext)

    persist = options.fetch(:persist, true)
    policy_revision = options[:policy_revision]
    persona = Plugent::Assistant::ShopPersona.load(context)
    snapshot = @memory.read_snapshot(account_id: context.account_id, session_key: session_key, policy_revision: policy_revision)
    preview = options[:previous_preview]
    if preview && preview[:version].is_a?(Integer) && preview[:version] == persona.publication_version
      previous_text = preview[:exchanges] || preview[:text]
    elsif preview && preview[:version].nil?
      previous_text = Array(preview[:exchanges]).map { |exchange| exchange.slice(:user) }
    end
    result = @orchestrator.call(
      context: context, message: message, history: snapshot[:history],
      session_state: snapshot[:state], persona: persona, language: language,
      turn_id: options[:turn_id], claim_token: options[:claim_token],
      expected_generation: options[:expected_generation], session_lock_key: options[:session_lock_key],
      dispatch_guard: options[:dispatch_guard], previous_preview: previous_text
    )
    checked = revalidate_evidence(context, bind_publication_version(persona.publication_version, result))
    proposal = build_proposal(snapshot, message, checked, policy_revision)
    proposal = Plugent::Assistant::ConversationMemory.handoff_proposal(snapshot, policy_revision) if !persist && checked[:outcome] == 'would_handoff'
    if persist && proposal
      if Plugent::Assistant::TurnResult.evidence_required?(checked)
        admitted = Plugent::Assistant::Agent::EvidenceRechecker.new.admit(
          context: context, sources: checked[:sources], dependencies: checked[:evidence_dependencies]
        ) { commit_proposal(context, session_key, proposal) }
        return stale_result(checked).except(:observed).merge(memory_proposal: nil) unless admitted
      else
        commit_proposal(context, session_key, proposal)
      end
    end
    checked.except(:observed).merge(memory_proposal: proposal)
  end

  private

  def bind_publication_version(version, result)
    return result unless result[:reason_code] == 'agentic_model_text' || Plugent::Assistant::TurnResult.evidence_required?(result)

    dependencies = Array(result[:evidence_dependencies]) + [{ kind: 'publication_version', version: version }]
    result.merge(evidence_dependencies: dependencies)
  end

  def revalidate_evidence(context, result)
    return result unless Plugent::Assistant::TurnResult.evidence_required?(result)
    return result if @rechecker.valid?(context: context, sources: result[:sources], dependencies: result[:evidence_dependencies])

    stale_result(result)
  end

  def stale_result(result)
    language = result[:language] || 'en'
    result.merge(
      outcome: 'safe_fallback',
      reason_code: 'stale_evidence',
      reply_text: Plugent::Assistant::Agent::SafetyPolicy.fallback_reply(language),
      sources: [],
      evidence_dependencies: nil,
      missing_topics: nil,
      quote_preview: nil,
      handoff: nil,
      observed: nil
    )
  end

  def build_proposal(snapshot, message, result, policy_revision)
    return if result[:reason_code] == 'preview_private_input'
    return unless Plugent::Assistant::TurnResult.rememberable?(result)

    next_state = Plugent::Assistant::Agent::SessionContext.next_state(
      previous: snapshot[:state], message: message, result: result,
      observed: result[:observed], policy_revision: policy_revision
    )
    {
      expected_version: snapshot[:version],
      user_message: result[:outcome] == 'answer' ? message : nil,
      assistant_message: result[:outcome] == 'answer' ? result[:reply_text] : nil,
      state: next_state
    }
  end

  def commit_proposal(context, session_key, proposal)
    @memory.commit_proposal(
      account_id: context.account_id,
      session_key: session_key,
      proposal: proposal,
      expected_version: proposal[:expected_version]
    )
  end
end
