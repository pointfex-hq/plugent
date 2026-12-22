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

  it 'keeps turn and round token counts, leaving unreported cached tokens absent', :aggregate_failures do
    marker = 'MARKER-CACHE-7A1'
    rounds = [
      { type: 'model_round', round: 1, usage: { input_tokens: 3000, output_tokens: 20, cached_input_tokens: nil, note: marker } },
      { type: 'model_round', round: 2, usage: { input_tokens: 3400, output_tokens: 30, cached_input_tokens: 2816 } },
      { type: 'model_round', round: 3, usage: marker }
    ]
    trace = described_class.trace(usage: { input_tokens: 6400, output_tokens: 50, cached_input_tokens: 2816, extra: marker }, events: rounds)

    expect(trace[:usage]).to eq(input_tokens: 6400, output_tokens: 50, cached_input_tokens: 2816)
    expect(trace[:events]).to eq([
                                   { type: 'model_round', round: 1, input_tokens: 3000 },
                                   { type: 'model_round', round: 2, input_tokens: 3400, cached_input_tokens: 2816 },
                                   { type: 'model_round', round: 3 }
                                 ])
    expect(described_class.trace(usage: { input_tokens: 10, cached_input_tokens: 'many' })[:usage]).to eq(input_tokens: 10)
    expect(trace.to_json).not_to include(marker)
  end

  it 'keeps search match counts on tool calls only, as numbers', :aggregate_failures do
    marker = 'MARKER-MATCH-3C9'
    events = [
      { type: 'tool_call', tool: 'search_catalogue', status: 'ok', matches: { exact: 1, keyword: 2, spelling: 0, meaning: 1 } },
      { type: 'tool_call', tool: 'search_shop_knowledge', status: 'ok', matches: { keyword: 'two', meaning: 3, text: marker } },
      { type: 'tool_call', tool: 'get_product_details', status: 'ok', matches: marker },
      { type: 'model_round', round: 1, matches: { meaning: 4 } }
    ]
    trace = described_class.trace(events: events)

    expect(trace[:events].pluck(:matches)).to eq([{ exact: 1, keyword: 2, spelling: 0, meaning: 1 }, { meaning: 3 }, nil, nil])
    expect(trace.to_json).not_to include(marker)
  end
end
