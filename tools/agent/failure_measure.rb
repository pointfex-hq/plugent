# frozen_string_literal: true

# Offline functional comparison. Serialized bytes are not tokenizer/provider usage or latency.
require 'digest'
require 'json'

corpus_path = File.join(__dir__, 'assistant_failure_cases.json')
corpus = JSON.parse(File.read(corpus_path))
assistant = Plugent::Assistant
context = Plugent::AssistantContext.send(:new, account_id: 1, shop_name: 'Fictional Shop', channel: 'test_chat', actor_type: :owner_preview)
budget = Object.new
budget.define_singleton_method(:reserve) { |*| nil }
failures = %w[provider_timeout provider_quota provider_unavailable provider_auth_failed invalid_output]
original = ENV['PLUGENT_SALES_AWARE_FALLBACK']
rows = []

begin
  %w[control candidate].each do |mode|
    ENV['PLUGENT_SALES_AWARE_FALLBACK'] = (mode == 'candidate').to_s
    failures.each do |failure|
      corpus.fetch('cases').each do |fixture|
        provider = Object.new
        provider.define_singleton_method(:configured?) { true }
        provider.define_singleton_method(:supports_tools?) { true }
        provider.define_singleton_method(:model) { 'scripted-offline' }
        provider.define_singleton_method(:complete) do |_request|
          raise assistant::ProviderAdapter::Error.new(failure, failure_class: assistant::ProviderErrorClassifier.classify(reason: failure, http_status: nil))
        end
        runner = assistant::Agent::Orchestrator.new(provider: provider, tools: assistant::Agent::ToolRegistry.new,
                                                   budget: budget, offline_responder: nil, rate_limiter: nil, logger: Logger.new(File::NULL))
        result = runner.call(context: context, message: fixture.fetch('text'), language: fixture.fetch('language'))
        trace = result.fetch(:trace)
        event = trace.fetch(:events).find { |entry| entry[:type] == 'fallback' }
        if fixture['safety_reason']
          raise 'Safety precedence lost' unless result[:outcome] == 'would_handoff' && result[:reason_code] == fixture['safety_reason'] && trace[:attempts].zero?
        else
          raise "Unexpected failure outcome: #{fixture.fetch('id')}/#{result[:reason_code]}" unless result[:outcome] == 'safe_fallback' && result[:reason_code] == failure
          raise 'Invented handoff/evidence' unless result[:handoff].nil? && result[:sources].empty?
          raise 'Unknown usage lost' unless trace[:usage].nil? && trace[:attempts] == 1 && trace[:rounds] == 1
          raise 'Intent mismatch' if mode == 'candidate' && event&.fetch(:intent) != fixture.fetch('intent')
        end

        rows << { case_id: fixture.fetch('id'), language: fixture.fetch('language'), failure: failure, route: mode,
                  outcome: result[:outcome], reason: result[:reason_code], intent: event&.fetch(:intent),
                  attempts: trace[:attempts], tools: trace[:tool_calls], usage: trace[:usage],
                  request_contract_bytes: trace.dig(:serialized_bytes, :request_contract),
                  local_reply_bytes: result[:reply_text].bytesize, provider_latency_ms: nil }
      end
    end
  end
  files = %w[agent/prompt_builder.rb agent/terminal_plan.rb agent/orchestrator.rb agent/turn_trace.rb agent/limits.rb
             agent/displayed_choice.rb agent/pending_subject.rb agent/quote_request.rb agent/session_context.rb
             agent/session_details.rb agent/turn_evidence.rb agent/evidence_recovery.rb agent/recommendation_evaluator.rb
             agent_runtime.rb failure_fallback.rb offline_responder.rb provider_contract.rb tools/business_tools.rb tools/search_shop_knowledge.rb]
  hashes = files.to_h { |path| [path, Digest::SHA256.file(Rails.root.join('app/services/plugent/assistant', path)).hexdigest] }
  puts JSON.generate(measurement_version: 1, corpus_sha256: Digest::SHA256.file(corpus_path).hexdigest,
                     source_sha256: hashes, wire_schema_sha256: Digest::SHA256.file(File.join(__dir__, 'option_b_schemas.json')).hexdigest,
                     provider: 'scripted-no-network', tokens: nil, cost: nil,
                     limitation: 'No tokenizer, provider spend, seller-answer utility, fluency or live latency evidence', cases: rows)
ensure
  original.nil? ? ENV.delete('PLUGENT_SALES_AWARE_FALLBACK') : ENV['PLUGENT_SALES_AWARE_FALLBACK'] = original
end
