# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewDiagnostics do
  it 'retains only known final requests and numeric answer sizes across replay' do
    events = [
      { type: 'output_rejected', validation_stage: 'agentic_final', reason: 'final_tool_request',
        requested_tools: ['private', 'get_product_details'], arguments: { query: 'private' } },
      { type: 'output_rejected', validation_stage: 'agentic_answer', reason: 'oversized',
        output_chars: 'private', character_limit: 4000, requested_tools: ['private'] }
    ]
    trace = described_class.trace(events: events)
    expect(trace[:events].first[:requested_tools]).to eq(['get_product_details'])
    expect(trace[:events].last[:character_limit]).to eq(4000)
    expect(trace.to_json).not_to include('private')
    expect(described_class.trace(trace)).to eq(trace)
  end

  it 'projects only resolved quote lines and filters them again on replay' do
    line = { item_id: 42, variant_id: 9, quantity: 3, note: 'private' }
    result = { ok: false, data: { lines: [line], rejected_lines: [{ item_id: 77 }] } }
    event = { type: 'tool_call', tool: 'calculate_quote', status: 'error' }
    event.merge!(described_class.read_status('calculate_quote', result))
    event[:resolved_lines] = Array(event[:resolved_lines]) + [{ item_id: 'private', quantity: 5 }]
    trace = described_class.trace(events: [event])
    expect(trace[:events].first).to include(calculation: 'partial', resolved_lines: [line.except(:note)])
    expect(described_class.trace(trace)).to eq(trace)
    expect(trace.to_json).not_to include('private', '77')
  end

  it 'keeps distinct discovery flags and discards arbitrary sort text' do
    data = { scan_complete: true, all_returned: false, sort: 'private', offset: 10 }
    status = described_class.read_status('search_catalogue', { ok: true, data: data })
    expect(status).to include(scan_complete: true, all_returned: false, offset: 10)
    expect(status).not_to have_key(:sort)
  end

  it 'retains coverage for a policy page and only known filter names for catalogue reads' do
    catalogue = { filters_applied: %w[attributes private], filters_relaxed: %w[category] }
    policy = { scope: { item_id: 8 }, scan_complete: true, all_returned: false, offset: 2 }
    events = [['search_catalogue', catalogue], ['search_shop_knowledge', policy]].map do |tool, data|
      { tool: tool, type: 'tool_call' }.merge(described_class.read_status(tool, { ok: true, data: data }))
    end
    trace = described_class.trace(events: events)
    expect(trace[:events].first).to include(filters_applied: ['attributes'], filters_relaxed: ['category'])
    expect(trace[:events].last).to include(scan_complete: true, all_returned: false, offset: 2, resolved_item_id: 8)
    expect(described_class.trace(trace)).to eq(trace)
  end

  it 'keeps rejected identities and raw destinations outside the preview' do
    trace = Plugent::Assistant::Agent::TurnTrace.new(started: 0, timeout_seconds: 60, initial_model: 'test', clock: -> { 0 })
    args = { 'location' => 'private destination', 'lines' => [{ 'item_id' => 881 }] }
    result = { ok: false, data: { rejected_lines: [{ item_id: 881 }] } }
    trace.record_tool_result(tool: 'calculate_quote', arguments: args, result: result, started: 0, agentic: true, executed: args.except('location'))
    projected = described_class.trace(trace.to_h)
    expect(projected[:events].first).to include(location_status: 'removed', calculation: 'failed')
    expect(projected.to_json).not_to include('881', 'private destination')
    expect(described_class.trace(projected)).to eq(projected)
  end

  it 'uses a shared Agentic baseline without changing other mode defaults' do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('PLUGENT_AGENT_MAX_TOOL_CALLS').and_return(nil)
    allow(ENV).to receive(:[]).with('PLUGENT_AGENT_MAX_ROUNDS').and_return(nil)
    allow(ENV).to receive(:[]).with('PLUGENT_REPLY_MODE').and_return('agentic')
    limits = Plugent::Assistant::Agent::Limits
    expect(limits.from_env).to have_attributes(max_model_rounds: 4, max_tool_calls: 10)
    expect(limits.from_env(max_tool_calls: 2).max_tool_calls).to eq(2)
    allow(ENV).to receive(:[]).with('PLUGENT_REPLY_MODE').and_return('agent')
    expect(limits.from_env.max_tool_calls).to eq(6)
  end

  it 'keeps the shop locale secondary in Agentic only' do
    persona = Plugent::Assistant::ShopPersona.new(shop_name: 'Kiln', language: 'bn')
    expect(persona.prompt_section).to include('Shop default language: Bangla')
    expect(persona.prompt_section(agentic: true)).to include('fallback only: Bangla')
    expect(Plugent::Assistant::Agent::AgenticTurn::INSTRUCTIONS).to include('BDT')
  end
end
