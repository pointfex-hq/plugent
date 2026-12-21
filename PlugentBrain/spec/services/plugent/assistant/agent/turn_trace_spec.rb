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
    expect(trace.to_h).to include(attempts: 1, usage: { input_tokens: 40, output_tokens: 10, thinking_tokens: 2, cached_input_tokens: nil })

    trace.record_provider_error(Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout', {}))
    expect(trace.to_h).to include(attempts: 2, usage: nil)
  end

  it 'S07-08 marks missing or malformed usage unknown instead of reporting a false zero' do
    trace.record_model_round(response.with(usage: { input_tokens: 40, output_tokens: nil, thinking_tokens: 0 }), 100.0)
    expect(trace.to_h).to include(attempts: 1, usage: nil)
  end

  it 'S07-08 retains unknown usage for an auxiliary failed attempt hidden by a successful router response' do
    retried = response.with(telemetry: { attempts: [{ failure: 'provider_quota' }, { http_status: 200 }] })
    trace.record_model_round(retried, 100.0)
    expect(trace.to_h).to include(attempts: 2, usage: nil)
  end

  it 'S07-08 measures every serialized request including retry attempts without retaining buyer prose' do
    request = Plugent::Assistant::ProviderContract.request(messages: [Plugent::Assistant::ProviderContract.user_message('FictionalPrivateMarker')])
    trace.record_request(request)
    bytes = JSON.generate(messages: request.messages.map(&:to_h), tools: []).bytesize
    trace.record_model_round(response.with(telemetry: { attempts: [{ failure: 'provider_quota' }, {}] }), 100.0)
    expect(trace.to_h.dig(:serialized_bytes, :request_contract)).to eq(bytes * 2)
    expect(trace.to_h.dig(:serialized_bytes, :successful_response_contract)).to be_positive
    expect(trace.to_h.to_json).not_to include('FictionalPrivateMarker')
    expect(trace.to_h[:usage]).to be_nil
  end

  it 'does not retain an unknown provider error as operational prose' do
    trace.record_provider_error(Plugent::Assistant::ProviderAdapter::Error.new('FictionalSensitiveError', {}))
    expect(trace.to_h.to_json).not_to include('FictionalSensitiveError')
    expect(trace.to_h[:events].last).to include(error: 'provider_unavailable')
  end
end
