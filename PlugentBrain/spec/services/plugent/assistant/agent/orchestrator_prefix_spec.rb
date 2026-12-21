# frozen_string_literal: true

require 'rails_helper'

# Provider prefix caching reuses work only when a request starts with exactly what an earlier request sent.
# Each round must resend the previous round unchanged with the same tool list, and turns in one shop must share
# their opening system message. See docs/SEARCH-AND-CACHING-PLAN.md (A1). Pending examples name the task that
# fixes them, and fail once that task lands so the marker is removed.
RSpec.describe Plugent::Assistant::Agent::Orchestrator do
  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:context) do
    Plugent::AssistantContext.send(:new, account_id: 7, shop_name: 'Kotha Fashion', channel: 'test_chat', actor_type: :owner_preview)
  end
  let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, reserve: nil) }
  let(:tools) do
    registry = Plugent::Assistant::Agent::ToolRegistry.new
    registry.register(name: 'search_catalogue', description: 'Search shop products',
                      parameters: { type: 'object', properties: { query: { type: 'string' } }, required: ['query'] }) do
      { ok: true, data: { items: [{ id: 101, name: 'Midnight Kurta' }], total_matches: 1, coverage_complete: true } }
    end
    registry.register(name: 'get_product_details', description: 'Fetch product details',
                      parameters: { type: 'object', properties: { item_id: { type: 'integer' } }, required: ['item_id'] }) do |arguments:, context:|
      item = { id: arguments['item_id'], revision: 2, name: 'Midnight Kurta', price_mode: 'fixed', price_bdt: '1850.00',
               custom_fields: { 'material' => 'Cotton' }, stock: 4, stock_state: 'in_stock' }
      { ok: true, data: { found: true, item: item },
        sources: [{ kind: 'catalogue_item', id: arguments['item_id'], revision: 2, account_id: context.account_id }] }
    end
    registry
  end

  def recording_provider(responses)
    queue = responses.dup
    provider = Struct.new(:model, :requests) do
      def configured? = true
      def supports_tools? = true
    end.new('test/model', [])
    provider.define_singleton_method(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      requests << request
      step = queue.shift
      step.is_a?(Proc) ? step.call(request) : step
    end
    provider
  end

  def response(content: nil, tool_calls: [], cached: nil)
    contract::Response.new(
      content: content, tool_calls: tool_calls, finish_reason: tool_calls.any? ? 'tool_calls' : 'stop',
      usage: { input_tokens: 50, output_tokens: 20, thinking_tokens: 0, cached_input_tokens: cached },
      provider: 'test', model: 'test/model', model_version: 'test/model', telemetry: { http_status: 200 }
    )
  end

  def call(name, arguments)
    contract::ToolCall.new(id: "call_#{name}", name: name, arguments: arguments, raw_arguments: arguments.to_json, malformed: false)
  end

  def first_ref(request)
    read = request.messages.reverse.find { |message| message.role == 'tool' }
    JSON.parse(read.content).fetch('claims').first.fetch('ref')
  end

  def grounded_answer
    ->(request) { response(content: { mode: 'grounded', parts: [{ text: 'Here it is.' }, { ref: first_ref(request) }] }.to_json) }
  end

  def run(provider, message, **)
    described_class.new(provider: provider, tools: tools, budget: budget, logger: Logger.new(nil)).call(context: context, message: message, **)
  end

  def starts_with?(later, earlier)
    later.messages.first(earlier.messages.size) == earlier.messages
  end

  def tool_names(request)
    request.tools.map(&:name)
  end

  describe 'a turn with several lookup rounds' do
    let(:provider) do
      recording_provider([
                           response(tool_calls: [call('search_catalogue', { 'query' => 'black panjabi' })]),
                           response(tool_calls: [call('get_product_details', { 'item_id' => 101 })]),
                           grounded_answer
                         ])
    end

    before { run(provider, 'Do you have a black panjabi, and what is it made of?', language: 'en') }

    it 'resends every earlier message unchanged in each later round' do
      expect(provider.requests.size).to eq(3)
      provider.requests.each_cons(2) { |earlier, later| expect(starts_with?(later, earlier)).to be(true) }
    end

    it 'sends the same tool list in every round' do
      expect(provider.requests.map { |request| tool_names(request) }.uniq)
        .to eq([%w[search_catalogue get_product_details submit_reply report_uncertainty]])
    end
  end

  describe 'a turn with a correction round' do
    let(:provider) do
      recording_provider([
                           response(tool_calls: [call('get_product_details', { 'item_id' => 101 })]),
                           response(content: ''),
                           ->(request) { response(tool_calls: [call('submit_reply', { 'parts' => [{ 'ref' => first_ref(request) }] })]) }
                         ])
    end

    before { run(provider, 'What is the kurta made of?', language: 'en') }

    it 'runs the correction as a third round' do
      expect(provider.requests.size).to eq(3)
      expect(starts_with?(provider.requests[1], provider.requests[0])).to be(true)
    end

    it 'resends the rejected round unchanged and appends the feedback last' do
      expect(starts_with?(provider.requests[2], provider.requests[1])).to be(true)
      expect(provider.requests[2].messages.size).to eq(provider.requests[1].messages.size + 1)
      expect(provider.requests[2].messages.last).to have_attributes(role: 'system', content: include('previous reply was rejected'))
    end

    # A3 keeps the correction final-only: a lookup there would lose the correction. It accepts one cache miss.
    it 'limits the correction round to the final tools' do
      expect(tool_names(provider.requests[1])).to eq(%w[search_catalogue get_product_details submit_reply report_uncertainty])
      expect(tool_names(provider.requests[2])).to eq(%w[submit_reply report_uncertainty])
    end
  end

  describe 'cached prompt tokens in the trace' do
    it 'adds reported counts per round and in total' do
      provider = recording_provider([
                                      response(tool_calls: [call('get_product_details', { 'item_id' => 101 })]),
                                      lambda { |request|
                                        response(content: { mode: 'grounded', parts: [{ ref: first_ref(request) }] }.to_json, cached: 40)
                                      }
                                    ])
      trace = run(provider, 'What is the kurta made of?', language: 'en')[:trace]

      expect(trace[:usage]).to include(input_tokens: 100, cached_input_tokens: 40)
      rounds = trace[:events].select { |event| event[:type] == 'model_round' }
      expect(rounds.map { |event| event[:usage][:cached_input_tokens] }).to eq([nil, 40])
    end

    it 'keeps the total unknown when no round reports cached tokens' do
      provider = recording_provider([response(content: { mode: 'unavailable', text: 'I am not sure.' }.to_json)])
      expect(run(provider, 'Do you sell hats?', language: 'en').dig(:trace, :usage)).to include(cached_input_tokens: nil)
    end
  end

  describe 'two turns in the same shop' do
    it 'open with the same system message whatever the buyer language or session' do
      english = recording_provider([response(content: { mode: 'unavailable', text: 'I am not sure.' }.to_json)])
      bangla = recording_provider([response(content: { mode: 'unavailable', text: 'আমি নিশ্চিত নই।' }.to_json)])
      run(english, 'Do you sell hats?', language: 'en')
      run(bangla, 'টুপি আছে?', language: 'bn', session_state: { 'language' => 'bn', 'selected_item_id' => 101 })

      expect(bangla.requests.first.messages.first).to eq(english.requests.first.messages.first)
      turn_block = bangla.requests.first.messages[-2]
      expect(turn_block.role).to eq('system')
      expect(turn_block.content).to include('detected: bn')
      expect(bangla.requests.first.messages.first.content).not_to include('detected:')
    end
  end
end
