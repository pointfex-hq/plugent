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
end
