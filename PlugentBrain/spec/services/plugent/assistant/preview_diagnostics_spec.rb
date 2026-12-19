# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewDiagnostics do
  it 'drops nested data, malformed fields, unrecognized identifiers and arbitrary errors' do
    marker = 'PrivateCaption42'
    entry = { type: 'tool_call', arguments: { nested: marker }, result_summary: marker, error: marker,
              status: marker, tool: marker, duration_ms: marker }
    trace = described_class.trace(model: marker, provider: marker, rounds: [marker], events: [nil, marker] + ([entry] * 100))
    expect(trace[:events]).to eq([{ type: 'tool_call' }] * 30)
    expect(trace.to_json).not_to include(marker)
    expect(described_class.failure(marker)).to eq('provider_unavailable')
    expect(described_class.trace(events: marker)[:events]).to be_empty
  end

  it 'preserves allowlisted diagnostic metadata and drops arbitrary failure strings', :aggregate_failures do
    marker = 'MARKER-P25A-9F7C2E'
    good_event = {
      type: 'provider_error', round: 1, http_status: 400, stage: 'http_exchange',
      failure_class: 'bad_request', provider_error_code: 'tool_use_failed',
      wire_bytes: 4537, estimated_input_tokens: 5049
    }
    bad_event = {
      type: 'provider_error', round: 1, http_status: 999, stage: marker,
      failure_class: marker, provider_error_code: marker, wire_bytes: marker
    }

    trace = described_class.trace(provider: 'groq', model: 'openai/gpt-oss-20b', rounds: 1, attempts: 2, events: [good_event, bad_event])
    expect(trace[:attempts]).to eq(2)
    expect(trace[:events].first).to eq(good_event)
    expect(trace[:events].last).to eq(type: 'provider_error', round: 1)
    expect(trace.to_json).not_to include(marker)
  end
end
