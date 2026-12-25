# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewDiagnostics do
  let(:trace_recorder) do
    Plugent::Assistant::Agent::TurnTrace.new(started: 0, timeout_seconds: 10, initial_model: nil, clock: -> { 1 })
  end

  it 'separates rejected outputs from provider failures without leaking malformed values on replay', :aggregate_failures do
    marker = 'RejectedClaimMarker'
    trace_recorder.next_round!
    trace_recorder.record_rejection(:unverified_plan, :seller_claim)
    trace_recorder.record_rejection(marker, marker)
    trace_recorder.record_provider_error(Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout'))
    raw = trace_recorder.to_h
    expect(raw.to_json).not_to include(marker)
    raw[:events][1].merge!(reason: marker, validation_stage: marker)
    view = described_class.trace(raw)
    expect(view[:events].first).to eq(type: 'output_rejected', round: 1, reason: 'unverified_plan', validation_stage: 'seller_claim')
    expect(view[:events][1]).to eq(type: 'output_rejected', round: 1)
    expect(view[:events].last[:type]).to eq('provider_error')
    expect(view[:usage]).to be_empty
    expect(view[:usage_incomplete]).to be(true)
    expect(described_class.trace(view)).to eq(view)
  end

  it 'counts serialized message bytes and never substitutes a reservation for incomplete cost' do
    messages = [Plugent::Assistant::ProviderContract.user_message('দাম?')]
    trace_recorder.measure_prompt(messages)
    trace_recorder.record_budget_reservation(90_000)
    trace_recorder.record_settlement(Struct.new(:state, :settled_micro_bdt).new('settled', 50))
    response = Struct.new(:provider, :model, :telemetry, :finish_reason, :tool_calls, :usage).new('groq', nil, {}, 'stop', [], nil)
    trace_recorder.record_model_round(response, 0)
    expect(described_class.trace(trace_recorder.to_h)).to include(prompt_bytes: JSON.generate(messages.map(&:to_h)).bytesize, settled_micro_bdt: 50)
    trace_recorder.record_provider_error(Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout'))
    expect(described_class.trace(trace_recorder.to_h)[:settled_micro_bdt]).to be_nil
  end

  it 'distinguishes explicit zeroes from missing usage and preserves reported counts after partial failure', :aggregate_failures do
    counts = { input_tokens: 8, output_tokens: 0, thinking_tokens: 2, cached_input_tokens: 0 }
    response = Struct.new(:provider, :model, :telemetry, :finish_reason, :tool_calls, :usage).new('groq', nil, {}, 'stop', [], counts)
    trace_recorder.next_round!
    trace_recorder.record_model_round(response, 0)
    view = described_class.trace(trace_recorder.to_h)
    expect(view[:usage_incomplete]).to be(false)
    expect(view[:usage]).to eq(counts)
    expect(described_class.trace(view)).to eq(view)

    trace_recorder.next_round!
    response.usage = nil
    trace_recorder.record_model_round(response, 0)
    expect(described_class.trace(trace_recorder.to_h)).to include(usage: counts, usage_incomplete: true)
  end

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
  it 'reports per-read limits and calculator state without values, arguments or arbitrary labels' do
    line = { lines: [{ quantity: 11 }], total_bdt: '12345' }
    [line, line.merge(needs_zone_choice: true), line.merge(offer_unresolved: true), {}].each do |data|
      trace_recorder.record_tool_result(tool: 'calculate_quote', arguments: {}, result: { ok: true, data: data }, started: 0, agentic: true)
    end
    trace_recorder.record_tool_result(tool: 'search_shop_knowledge', arguments: {},
                                      result: { ok: true, data: { scope: { item_id: 43 }, all_returned: false } }, started: 0, agentic: true)
    events = described_class.trace(trace_recorder.to_h)[:events]
    expect(events.pluck(:calculation).compact).to eq(%w[complete conditional partial failed])
    expect(events.last).to include(policy_scope: 'item', coverage: 'partial')
    expect(events.to_json).not_to include('12345', 'quantity')
    expect(described_class.event(events.first.merge(calculation: 'hidden'))).not_to have_key(:calculation)
  end

end
