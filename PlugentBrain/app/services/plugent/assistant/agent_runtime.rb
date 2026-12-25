# frozen_string_literal: true

class Plugent::Assistant::AgentRuntime
  def initialize(provider: Plugent::Assistant::ProviderRouter.for_agent,
                 tools: Plugent::Assistant::Tools::BusinessTools.default_registry(agentic: true),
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

    raise ArgumentError, 'owner_preview_required' unless context.channel == 'test_chat' && context.actor_type == :owner_preview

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
    checked.except(:observed).merge(memory_proposal: nil)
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
      reply_text: Plugent::Assistant::PreviewText.fallback_reply(language),
      sources: [],
      evidence_dependencies: nil,
      missing_topics: nil,
      quote_preview: nil,
      handoff: nil,
      observed: nil
    )
  end
end
