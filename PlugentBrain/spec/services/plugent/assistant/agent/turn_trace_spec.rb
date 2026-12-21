# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::TurnTrace do
  let(:clock) { -> { 100.0 } }
  let(:trace) { described_class.new(started: 100.0, timeout_seconds: 60, initial_model: 'fictional', clock: clock) }
  let(:response) do
    Plugent::Assistant::ProviderContract::Response.new(
      content: '{}', tool_calls: [], finish_reason: 'stop',
      usage: { input_tokens: 40, output_tokens: 10, thinking_tokens: 2 },
      provider: 'openai_compatible', model: 'fictional', model_version: 'fictional', telemetry: {}
    )
  end

  it 'S07-08 counts known rounds and marks the whole turn unknown after a failed attempt' do
    trace.record_model_round(response, 100.0)
    expect(trace.to_h).to include(attempts: 1, usage: { input_tokens: 40, output_tokens: 10, thinking_tokens: 2 })

    trace.record_provider_error(Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout', {}))
    expect(trace.to_h).to include(attempts: 2, usage: nil)
  end

  it 'S07-08 marks missing or malformed usage unknown instead of reporting a false zero' do
    trace.record_model_round(response.with(usage: { input_tokens: 40, output_tokens: nil, thinking_tokens: 0 }), 100.0)
    expect(trace.to_h).to include(attempts: 1, usage: nil)
  end
end
