# frozen_string_literal: true

# Run with Rails loaded. Reports serialized sizes only; provider token usage is unknown offline.
require 'json'

contract = Plugent::Assistant::ProviderContract
builder = Plugent::Assistant::Agent::PromptBuilder
limits = Plugent::Assistant::Agent::Limits.from_env
context = Plugent::AssistantContext.send(:new, account_id: 1, shop_name: 'Fictional Shop', channel: 'test_chat', actor_type: :owner_preview)
tools = Plugent::Assistant::Tools::BusinessTools.default_registry.definitions.map(&:to_h)
tools << Plugent::Assistant::Agent::Orchestrator::UNCERTAIN.to_h

{ 'en' => 'AB-1 price?', 'bn' => 'AB-1 দাম কত?', 'banglish' => 'AB-1 er dam koto?' }.each do |language, question|
  messages = builder.build_messages(limits: limits, context: context, message: question, history: [],
                                    language: language, persona: nil, session_state: nil, system_instructions: nil)
  raise 'unexpected prompt shape' unless messages.map(&:role) == %w[system system user]

  serialized = JSON.generate(messages: messages.map(&:to_h), tools: tools)
  system_bytes = messages.select { |message| message.role == 'system' }.sum { |message| message.content.bytesize }
  puts JSON.generate(language: language, system_bytes: system_bytes,
                     tool_definitions_bytes: JSON.generate(tools).bytesize, request_bytes: serialized.bytesize)
end
