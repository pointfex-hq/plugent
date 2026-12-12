# frozen_string_literal: true

class Plugent::Assistant::AgentRuntime
  def initialize(provider: Plugent::Assistant::ProviderRouter.for_agent,
                 tools: Plugent::Assistant::Tools::BusinessTools.default_registry,
                 memory: Plugent::Assistant::ConversationMemory.new,
                 budget: Plugent::Assistant::ReplyBudget.new,
                 **options)
    @memory = memory
    @orchestrator = Plugent::Assistant::Agent::Orchestrator.new(
      provider: provider, tools: tools,
      limits: options.fetch(:limits, Plugent::Assistant::Agent::Limits.from_env),
      budget: budget,
      logger: options.fetch(:logger, Rails.logger)
    )
  end

  def call(context:, session_key:, message:, language: nil)
    raise ArgumentError, 'assistant_context_required' unless context.is_a?(Plugent::AssistantContext)

    persona = Plugent::Assistant::ShopPersona.load(context)
    history = @memory.read(account_id: context.account_id, session_key: session_key)
    result = @orchestrator.call(
      context: context, message: message, history: history, persona: persona, language: language
    )
    persist_turn(context, session_key, message, result)
    result
  end

  private

  def persist_turn(context, session_key, message, result)
    return unless result[:outcome] == 'answer' && result[:reply_text].present?

    @memory.append(
      account_id: context.account_id,
      session_key: session_key,
      user_message: message,
      assistant_message: result[:reply_text]
    )
  end
end
