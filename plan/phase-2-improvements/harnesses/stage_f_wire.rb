# frozen_string_literal: true

# Test-only serialization sample. No network transport or actual credential.
require_relative 'stack'
require_relative 'stage_f_plan'

adapter = A::OpenaiCompatible.new(key: nil, model: StageFPlan.plan[:model], base_url: 'https://example.invalid')
adapter.define_singleton_method(:connection) { |*| raise 'network disabled' }
abort 'Tool replay failed' unless adapter.replay_tool_contract?

contract = A::ProviderContract
tools = A::Tools::BusinessTools.default_registry.definitions
StageFPlan::CASES.each do |name, inputs|
  inputs.each_with_index do |input, index|
    request = contract.request(messages: [contract.user_message(input)], tools: tools)
    wire = adapter.send(:build_completion_request, request)
    raise 'Unexpected credentials' if wire['Authorization']
    raise 'Missing tools' unless JSON.parse(wire.body).fetch('tools').length == tools.length

    size = wire.body.bytesize
    puts JSON.generate(case_id: name, turn_index: index + 1, sample: 'user_and_tools_only',
                       wire_bytes: size, limiter_estimated_tokens: (size / 4) + 512,
                       reservation_estimated_tokens: size + A::ProviderPricing::PROMPT_FRAMING_TOKENS,
                       output_ceiling: adapter.max_output_tokens, dispatched: 0)
  end
end
