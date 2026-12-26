# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::Orchestrator do
  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:context) do
    Plugent::AssistantContext.send(:new, account_id: 7, shop_name: 'Kotha Fashion', channel: 'test_chat', actor_type: :owner_preview)
  end
  let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, reserve: nil) }
  let(:logs) { StringIO.new }
  let(:now) { [100.0] }
  let(:clock) { -> { now.first } }
  let(:tools) { build_tools }

  def build_tools
    registry = Plugent::Assistant::Agent::ToolRegistry.new
    register_search_tool(registry)
    register_details_tool(registry)
    registry
  end

  def register_search_tool(registry)
    schema = { type: 'object', properties: { query: { type: 'string', maxLength: 80 } }, required: ['query'] }
    registry.register(name: 'search_catalogue', description: 'Search shop products', parameters: schema) do |arguments:, context:|
      {
        ok: true,
        data: [{ id: 101, name: 'Black Cotton Panjabi', shop_id: context.account_id, query: arguments['query'] }],
        sources: [{ type: 'catalogue_item', id: 101 }]
      }
    end
  end

  def register_details_tool(registry)
    schema = { type: 'object', properties: { item_id: { type: 'integer', minimum: 1 } }, required: ['item_id'] }
    registry.register(name: 'get_product_details', description: 'Fetch product details and stock', parameters: schema) do |arguments:, context:|
      {
        ok: true,
        data: { found: true, item: { id: arguments['item_id'], revision: 2, name: 'Black Cotton Panjabi',
                                     price_mode: 'fixed', price_bdt: '1850.00', custom_fields: { 'material' => '100% Cotton' },
                                     stock: 4, stock_state: 'in_stock' } },
        sources: [{ kind: 'catalogue_item', id: arguments['item_id'], revision: 2, account_id: context.account_id }]
      }
    end
  end

  def fake_provider(responses:, supports_tools: true, configured: true)
    recorded_requests = []
    queue = responses.dup
    provider = Struct.new(:configured, :supports_tools, :model, :requests) do
      def configured?
        configured
      end

      def supports_tools?
        supports_tools
      end
    end.new(configured, supports_tools, 'openai/gpt-oss-20b', recorded_requests)

    provider.define_singleton_method(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      recorded_requests << request
      step = queue.shift
      step.is_a?(Proc) ? step.call(request) : step
    end
    provider
  end

  def tool_response(tool_calls, input_tokens: 50, output_tokens: 20)
    contract::Response.new(
      content: nil, tool_calls: tool_calls, finish_reason: 'tool_calls',
      usage: { input_tokens: input_tokens, output_tokens: output_tokens, thinking_tokens: 5 },
      provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
    )
  end

  def text_response(content, input_tokens: 80, output_tokens: 30)
    contract::Response.new(
      content: content, tool_calls: [], finish_reason: 'stop',
      usage: { input_tokens: input_tokens, output_tokens: output_tokens, thinking_tokens: 4 },
      provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
    )
  end

  def build_call(id:, name:, arguments:, malformed: false)
    contract::ToolCall.new(
      id: id, name: name, arguments: arguments,
      raw_arguments: malformed ? '{bad' : JSON.generate(arguments), malformed: malformed
    )
  end

  it 'gives a timed search tool the time left in the turn and keeps match counts in the trace only' do
    budgets = []
    registry = Plugent::Assistant::Agent::ToolRegistry.new
    registry.register(name: 'search_shop_knowledge', description: 'Search policies', timed: true,
                      parameters: { type: 'object', properties: { query: { type: 'string' } }, required: ['query'] }) do |time_budget:, **|
      budgets << time_budget
      { ok: true, data: { entries: [] }, sources: [], internal_meta: { matches: { keyword: 0, meaning: 2, spelling: 'x' } } }
    end
    provider = fake_provider(responses: [
                               lambda { |_request|
                                 now[0] += 15.0
                                 tool_response([build_call(id: 'c1', name: 'search_shop_knowledge', arguments: { 'query' => 'returns' })])
                               },
                               text_response('I’m not sure about returns. Please check with the shop owner.')
                             ])
    orchestrator = described_class.new(provider: provider, tools: registry, budget: budget, logger: Logger.new(logs), clock: clock)

    result = orchestrator.call(context: context, message: 'Can I return this?')

    expect(result[:trace]).to include(tool_calls: 1)
    expect(budgets).to eq([45.0])
    expect(result.dig(:trace, :events).find { |event| event[:type] == 'tool_call' }[:matches]).to eq(keyword: 0, meaning: 2)
    tool_message = provider.requests.last.messages.find { |message| message.role == 'tool' }
    expect(JSON.parse(tool_message.content)).to eq('ok' => true, 'data' => { 'entries' => [] })
  end

  it 'rejects unknown tools, malformed arguments, and duplicate identical calls safely' do
    executed_count = 0
    guarded_tools = Plugent::Assistant::Agent::ToolRegistry.new
    guarded_tools.register(
      name: 'search_catalogue', description: 'Search',
      parameters: { type: 'object', properties: { query: { type: 'string' } }, required: ['query'] }
    ) do |arguments:, context:|
      executed_count += 1
      { ok: true, data: { query: arguments['query'], account_id: context.account_id } }
    end

    provider = fake_provider(responses: [
                               tool_response([
                                               build_call(id: 'c1', name: 'run_sql', arguments: { 'sql' => 'SELECT 1' }),
                                               build_call(id: 'c2', name: 'search_catalogue', arguments: nil, malformed: true),
                                               build_call(id: 'c3', name: 'search_catalogue', arguments: { 'query' => 'shirt' }),
                                               build_call(id: 'c4', name: 'search_catalogue', arguments: { 'query' => 'shirt' })
                                             ]),
                               text_response('I found matching shirts in the catalogue.'),
                               text_response('Unverified response again.')
                             ])
    orchestrator = described_class.new(provider: provider, tools: guarded_tools, budget: budget, logger: Logger.new(logs), clock: clock)

    result = orchestrator.call(context: context, message: 'Find a shirt')

    expect(result).to include(outcome: 'answer', reason_code: 'agentic_model_text', sources: [])
    expect(executed_count).to eq(1)
    tool_events = result.dig(:trace, :events).select { |event| event[:type] == 'tool_call' }
    expected_statuses = [
      %w[rejected unknown_tool],
      %w[rejected malformed_arguments],
      ['ok', nil],
      %w[rejected duplicate_tool_call]
    ]
    expect(tool_events.map { |event| [event[:status], event[:error]] }).to eq(expected_statuses)
  end

  it 'stops with safe_fallback when round budget, tool budget, or turn timeout is exhausted' do
    loop_provider = fake_provider(responses: [
                                    tool_response([build_call(id: 'c1', name: 'search_catalogue', arguments: { 'query' => 'a' })]),
                                    tool_response([build_call(id: 'c2', name: 'search_catalogue', arguments: { 'query' => 'b' })])
                                  ])
    limits = Plugent::Assistant::Agent::Limits.from_env(max_model_rounds: 2, max_tool_calls: 4)
    orchestrator = described_class.new(provider: loop_provider, tools: tools, limits: limits, budget: budget, logger: Logger.new(logs), clock: clock)
    expect(orchestrator.call(context: context, message: 'Show panjabi')).to include(outcome: 'safe_fallback', reason_code: 'budget_exhausted')

    tool_capped_provider = fake_provider(responses: [
                                           tool_response([
                                                           build_call(id: 'c1', name: 'search_catalogue', arguments: { 'query' => 'a' }),
                                                           build_call(id: 'c2', name: 'search_catalogue', arguments: { 'query' => 'b' })
                                                         ]),
                                           tool_response([build_call(id: 'last', name: 'search_catalogue', arguments: { 'query' => 'c' })])
                                         ])
    tool_limits = Plugent::Assistant::Agent::Limits.from_env(max_model_rounds: 4, max_tool_calls: 1)
    capped = described_class.new(provider: tool_capped_provider, tools: tools, limits: tool_limits, budget: budget,
                                 logger: Logger.new(logs), clock: clock)
    expect(capped.call(context: context, message: 'Show panjabi')).to include(outcome: 'safe_fallback', reason_code: 'budget_exhausted')

    slow_provider = fake_provider(responses: [
                                    lambda { |_req|
                                      now[0] += 61.0
                                      tool_response([build_call(id: 'c1', name: 'search_catalogue', arguments: { 'query' => 'a' })])
                                    }
                                  ])
    slow_orchestrator = described_class.new(provider: slow_provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
    expect(slow_orchestrator.call(context: context, message: 'Show panjabi')).to include(outcome: 'safe_fallback', reason_code: 'turn_timeout')
  end

  it 'keeps unrecognized provider messages out of diagnostics and logs' do
    failure = ->(_req) { raise Plugent::Assistant::ProviderAdapter::Error.new('PrivateCaption42', {}) }
    provider = fake_provider(responses: [failure])
    runner = described_class.new(provider: provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
    result = runner.call(context: context, message: 'Price?')

    expect(result[:reason_code]).to eq('provider_unavailable')
    expect(logs.string).not_to include('PrivateCaption42')
    expect(Plugent::Assistant::PreviewDiagnostics.trace(result[:trace]).to_json).not_to include('PrivateCaption42')
  end

  it 'returns a safe fallback on provider outages, unconfigured provider, or unsupported tool capability' do
    quota_error = ->(_req) { raise Plugent::Assistant::ProviderAdapter::Error.new('provider_quota', { http_status: 429 }) }
    outage_provider = fake_provider(responses: [quota_error])
    orchestrator = described_class.new(provider: outage_provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
    outage_result = orchestrator.call(context: context, message: 'Price of panjabi?')
    expect(outage_result).to include(outcome: 'safe_fallback', reason_code: 'provider_quota')
    expect(outage_result.dig(:trace, :events).last).to include(type: 'provider_error', error: 'provider_quota', http_status: 429)

    unconfigured = fake_provider(responses: [], configured: false)
    expect(described_class.new(provider: unconfigured, tools: tools, budget: budget, logger: Logger.new(logs))
                            .call(context: context, message: 'Hi'))
      .to include(outcome: 'safe_fallback', reason_code: 'provider_unconfigured')

    no_tools = fake_provider(responses: [], supports_tools: false)
    expect(described_class.new(provider: no_tools, tools: tools, budget: budget, logger: Logger.new(logs))
                            .call(context: context, message: 'Hi'))
      .to include(outcome: 'safe_fallback', reason_code: 'provider_capability_unsupported')
  end

  it 'reserves daily spend via ReplyBudget before every model round' do
    reservations = []
    recording_budget = instance_double(Plugent::Assistant::ReplyBudget)
    allow(recording_budget).to receive(:reserve) do |account_id, micro_bdt|
      reservations << [account_id, micro_bdt]
      nil
    end
    provider = fake_provider(responses: [
                               tool_response([build_call(id: 'c1', name: 'search_catalogue', arguments: { 'query' => 'panjabi' })]),
                               text_response({ mode: 'clarify', question: 'item', text: 'Which item do you mean?' }.to_json)
                             ])
    orchestrator = described_class.new(provider: provider, tools: tools, budget: recording_budget, logger: Logger.new(logs), clock: clock)
    result = orchestrator.call(context: context, message: 'Show panjabi')

    expect(result[:outcome]).to eq('answer')
    expect(reservations.map(&:first)).to eq([7, 7])
    expect(reservations.map(&:last)).to all(be > 0)
    expect(result.dig(:trace, :reserved_micro_bdt)).to eq(reservations.sum(&:last))
  end

  it 'blocks model calls when daily quota is exhausted or budget is unavailable' do
    blocked_provider = fake_provider(responses: [text_response('Should not run')])
    exhausted_budget = instance_double(Plugent::Assistant::ReplyBudget, reserve: 'shop_quota_exceeded')
    blocked = described_class.new(provider: blocked_provider, tools: tools, budget: exhausted_budget, logger: Logger.new(logs), clock: clock)
                             .call(context: context, message: 'Price?')
    expect(blocked).to include(outcome: 'safe_fallback', reason_code: 'shop_quota_exceeded')

    unavailable_budget = instance_double(Plugent::Assistant::ReplyBudget, reserve: 'budget_unavailable')
    unavailable = described_class.new(provider: blocked_provider, tools: tools, budget: unavailable_budget, logger: Logger.new(logs), clock: clock)
                                 .call(context: context, message: 'Price?')
    expect(unavailable).to include(outcome: 'safe_fallback', reason_code: 'budget_unavailable')
    expect(blocked_provider.requests).to be_empty
  end

  it 'separates synthetic 400, 429, timeout, malformed output, and clarification while redacting buyer markers', :aggregate_failures do
    marker = 'MARKER-P25A-9F7C2E'
    bad_req = Plugent::Assistant::ProviderAdapter::Error.new(
      'provider_unavailable',
      { http_status: 400, stage: 'http_exchange', failure_class: 'bad_request', provider_error_code: 'tool_use_failed', wire_bytes: 4529 }
    )
    rate_err = Plugent::Assistant::ProviderAdapter::Error.new(
      'provider_quota',
      { http_status: 429, stage: 'http_exchange', failure_class: 'rate_limit', provider_error_code: 'rate_limit_exceeded', wire_bytes: 4529 }
    )
    timeout_err = Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout', { stage: 'http_exchange', failure_class: 'timeout' })

    r400 = described_class.new(provider: fake_provider(responses: [->(_req) { raise bad_req }]), tools: tools, budget: budget,
                               logger: Logger.new(logs), clock: clock).call(context: context, message: "কাপড় কী? #{marker}")
    r429 = described_class.new(provider: fake_provider(responses: [->(_req) { raise rate_err }]), tools: tools, budget: budget,
                               logger: Logger.new(logs), clock: clock).call(context: context, message: "kapor ki? #{marker}")
    r_to = described_class.new(provider: fake_provider(responses: [->(_req) { raise timeout_err }]), tools: tools, budget: budget,
                               logger: Logger.new(logs), clock: clock).call(context: context, message: marker)
    r_bad = described_class.new(provider: fake_provider(responses: Array.new(2) { text_response('') }), tools: tools, budget: budget,
                                logger: Logger.new(logs), clock: clock).call(context: context, message: marker)
    r_clar = described_class.new(provider: fake_provider(responses: [text_response({ mode: 'clarify', question: 'item', text: 'Which item do you mean?' }.to_json)]), tools: tools, budget: budget,
                                 logger: Logger.new(logs), clock: clock).call(context: context, message: marker)

    expect(r400.dig(:trace, :events).last).to include(http_status: 400, failure_class: 'bad_request', provider_error_code: 'tool_use_failed')
    expect(r429.dig(:trace, :events).last).to include(http_status: 429, failure_class: 'rate_limit', provider_error_code: 'rate_limit_exceeded')
    expect(r_to.dig(:trace, :events).last).to include(failure_class: 'timeout', error: 'provider_timeout')
    expect(r_bad).to include(outcome: 'safe_fallback', reason_code: 'invalid_output')
    expect(r_clar).to include(outcome: 'answer', reason_code: 'agentic_model_text', sources: [])
    expect(logs.string).not_to include(marker)
    expect([r400, r429, r_to, r_bad, r_clar].map { |res| res[:trace] }.to_json).not_to include(marker)
  end

  describe 'independent agentic preview' do
    it 'reads current public details before generation without guessing a numeric filter' do
      registry = Plugent::Assistant::Agent::ToolRegistry.new
      register_details_tool(registry)
      allow(self).to receive(:tools).and_return(registry)
      question = 'কাপড় under 7k?'
      registry.register(name: 'search_catalogue', description: 'Search', parameters: Plugent::Assistant::Tools::SearchCatalogue::SCHEMA) do |arguments:, context:|
        expect(arguments).to eq('query' => question, 'limit' => 10)
        { ok: true, data: { items: [{ id: 101, name: 'Fabric', price_bdt: '9999' }], truncated: true }, sources: [] }
      end
      registry.register(name: 'list_catalogue_overview', description: 'Overview', parameters: Plugent::Assistant::Tools::ListCatalogueOverview::SCHEMA) do |**|
        { ok: true, data: { categories: ['Textiles'] }, sources: [] }
      end

      provider = fake_provider(responses: [text_response('Preview')])
      result = preview(provider, question)
      expect(result[:trace]).to include(rounds: 1, tool_calls: 3)
      messages = provider.requests.first.messages
      expect(messages.last.content).to eq(question)
      expect(messages[-2].content).to include('1850.00', '100% Cotton', 'Textiles', '"truncated":true')
      expect(messages[-2].content).not_to include('9999', '"stock":')
      expect(result).to include(sources: [], observed: {})
    end

    it 'makes one bounded shorter generation after cutoff without replaying unfinished text' do
      cut = text_response('unfinished text').with(finish_reason: 'length')
      provider = fake_provider(responses: [cut, text_response('A complete response')])
      expect(preview(provider, 'Explain refraction')[:reply_text]).to eq('A complete response')
      expect(provider.requests.size).to eq(2)
      expect(provider.requests.first.max_output_tokens).to eq(1024)
      expect(provider.requests.first.messages.map(&:content).join).not_to include('ran out of space')
      expect(provider.requests.last.messages.map(&:content).join).not_to include('unfinished text')
      empty = cut.with(content: nil)
      provider = fake_provider(responses: [empty, empty])
      expect(preview(provider, 'আলো কী?')[:reason_code]).to eq('output_truncated')
      expect(provider.requests.size).to eq(2)
    end

    it 'preserves successful reads and closes each tool call when a batch exceeds capacity' do
      calls = [101, 102].map { |id| build_call(id: "read#{id}", name: 'get_product_details', arguments: { 'item_id' => id }) }
      provider = fake_provider(responses: [tool_response(calls), text_response('Only the first item was checked.')])
      limits = Plugent::Assistant::Agent::Limits.from_env(max_model_rounds: 2, max_tool_calls: 1)
      result = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock, limits: limits,
                                   logger: Logger.new(logs)).call(context: context, message: 'Compare both')
      expect(result[:reason_code]).to eq('agentic_model_text')
      expect(result.dig(:trace, :tool_calls)).to eq(1)
      expect(provider.requests.last.tools).to be_empty
      responses = provider.requests.last.messages.select { |m| m.role == 'tool' }
      expect(responses.map(&:tool_call_id)).to eq(%w[read101 read102])
      expect(responses.first.content).to include('1850.00')
      expect(responses.last.content).to include('budget_exhausted')
    end

    def preview(provider, question)
      described_class.new(provider: provider, tools: tools, budget: budget, clock: clock, logger: Logger.new(logs)).call(context: context, message: question)
    end

    it 'keeps complete long previews and reports only counts for rejected text' do
      ['আ' * 4000, 'word ' * 450].each do |text|
        result = preview(fake_provider(responses: [text_response(text)]), 'Explain')
        expect(result).to include(reason_code: 'agentic_model_text', reply_text: text.strip, sources: [], observed: {})
      end
      ['', 'X' * 4001].each do |text|
        result = preview(fake_provider(responses: [text_response(text)]), 'Explain')
        expect(result[:reason_code]).to eq('invalid_output')
        events = Plugent::Assistant::PreviewDiagnostics.trace(result[:trace])[:events]
        expect(events.last).to include(validation_stage: 'agentic_answer', reason: text.empty? ? 'empty' : 'oversized',
                                       output_chars: text.size, character_limit: 4000)
        expect(events.to_s).not_to include('X' * 30)
      end
      expect(Plugent::Assistant::Agent::Limits.from_env(max_output_chars: 800).max_output_chars).to eq(800)
      expect(Plugent::Assistant::Agent::Limits.from_env.max_output_chars).to eq(4000)
    end

    it 'distinguishes undispatched final tool requests without copying arguments' do
      call = build_call(id: 'end', name: 'search_catalogue', arguments: { 'query' => 'hidden probe' })
      provider = fake_provider(responses: [tool_response([call])])
      limits = Plugent::Assistant::Agent::Limits.from_env(max_model_rounds: 1)
      result = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock, limits: limits,
                                   logger: Logger.new(logs)).call(context: context, message: 'Compare')
      expect(result[:reason_code]).to eq('budget_exhausted')
      events = Plugent::Assistant::PreviewDiagnostics.trace(result[:trace])[:events]
      expect(events.last).to include(reason: 'final_tool_request', requested_tools: ['search_catalogue'])
      expect(events.to_s).not_to include('hidden probe')
    end

    it 'reuses canonical identity for nested keys while preserving list order and unseen pages' do
      trace = Plugent::Assistant::Agent::TurnTrace.new(started: 100, timeout_seconds: 30, initial_model: 'offline', clock: clock)
      attrs = [{ 'field' => 'Weave', 'value' => 'linen' }, { 'field' => 'Width', 'value' => '12' }]
      args = { 'attributes' => attrs, 'category' => 'Fabric' }
      reordered = { 'category' => 'Fabric', 'attributes' => attrs.map { |v| v.to_a.reverse.to_h } }
      key = trace.call_key('search_catalogue', args)
      expect(trace.call_key('search_catalogue', reordered)).to eq(key)
      expect(trace.call_key('search_catalogue', args.merge('attributes' => attrs.reverse))).not_to eq(key)
      trace.record_seen(key)
      trace.record_complete_read(key)
      trace.allow_unshown_read(key)
      expect(trace.seen_count(key)).to eq(0)
      expect(trace.complete_read?(key)).to be(false)
    end

    it 'distinguishes completed policy scopes, changed items and continuation offsets' do
      registry = Plugent::Assistant::Agent::ToolRegistry.new
      reads = []
      registry.register(name: 'search_shop_knowledge', description: 'Policies',
                        parameters: Plugent::Assistant::Tools::AgenticKnowledge::SCHEMA) do |arguments:, **|
        reads << arguments
        { ok: true, data: { entries: [], ranked_count: 0, coverage_complete: true, offset: arguments.fetch('offset', 0) } }
      end
      allow(self).to receive(:tools).and_return(registry)
      args = { 'query' => 'মেরামত', 'item_id' => 7 }
      requests = [args, args.to_a.reverse.to_h, args.merge('item_id' => 8), args.merge('offset' => 1)]
      calls = requests.each_with_index.map { |v, i| build_call(id: i.to_s, name: 'search_shop_knowledge', arguments: v) }
      provider = fake_provider(responses: [tool_response(calls), text_response('Done')])
      preview(provider, '??')
      expect(reads).to eq(requests.values_at(0, 2, 3))
      notice = provider.requests.last.messages.find { |m| m.tool_call_id == '1' }.content
      expect(notice).to include('already complete')
      expect(notice).not_to include('মেরামত')
    end

    def unavailable_step(status = 503, wait = nil)
      lambda do |_request|
        raise Plugent::Assistant::ProviderAdapter::Error.new('provider_unavailable', http_status: status, retry_after_seconds: wait)
      end
    end

    it 'counts the retry separately without consuming another reasoning round' do
      provider = fake_provider(responses: [unavailable_step, text_response('Done')])
      runner = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock)
      expect(runner).to receive(:sleep).with(be_between(1.0, 2.0)).once
      result = runner.call(context: context, message: 'Hello')
      expect(result[:reply_text]).to eq('Done')
      expect(result[:trace]).to include(rounds: 1, attempts: 2, usage_incomplete: true)
      expect(provider.requests.map(&:messages).uniq.size).to eq(1)
      expect(budget).to have_received(:reserve).twice
    end

    it 'retries at most once per turn and respects retry-after and non-503 responses' do
      [[503, nil, 2], [503, 90, 1], [429, nil, 1], [502, nil, 1]].each do |status, wait, count|
        provider = fake_provider(responses: [unavailable_step(status, wait), unavailable_step])
        runner = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock)
        allow(runner).to receive(:sleep)
        expect(runner.call(context: context, message: 'Hello')[:reason_code]).to eq('provider_unavailable')
        expect(provider.requests.size).to eq(count)
      end
    end

    it 'settles each dispatched attempt once and preserves unique numbering through a later round' do
      ledger_budget = Plugent::Assistant::ReplyBudget.new
      attempted = []
      settled = []
      allow(ledger_budget).to receive(:reserve_attempt) do |**args|
        attempted << args[:attempt_no]
        Struct.new(:attempt_id).new(args[:attempt_no])
      end
      allow(ledger_budget).to receive(:mark_dispatching).and_return(true)
      allow(ledger_budget).to receive(:settle_attempt) do |**args|
        settled << [args[:attempt_id], args[:usage].nil?]
        Struct.new(:state, :settled_micro_bdt).new(args[:usage] ? 'settled' : 'unknown', 10)
      end
      lookup = build_call(id: 'lookup', name: 'get_product_details', arguments: { 'item_id' => 101 })
      provider = fake_provider(responses: [unavailable_step, tool_response([lookup]), text_response('Done')])
      runner = described_class.new(provider: provider, tools: tools, budget: ledger_budget, clock: clock)
      allow(runner).to receive(:sleep)
      result = runner.call(context: context, message: 'Hello')
      expect(result[:trace]).to include(rounds: 2, attempts: 3, usage_incomplete: true, settled_micro_bdt: nil)
      expect(attempted).to eq([1, 2, 3])
      expect(settled).to eq([[1, true], [2, false], [3, false]])
    end

    it 'stops when the new reservation is denied or the dispatch claim expires' do
      provider = fake_provider(responses: [unavailable_step, text_response('Never')])
      allow(budget).to receive(:reserve).and_return(nil, 'budget_exhausted')
      runner = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock)
      allow(runner).to receive(:sleep)
      expect(runner.call(context: context, message: 'Hello')[:reason_code]).to eq('budget_exhausted')
      expect(provider.requests.size).to eq(1)
      allow(budget).to receive(:reserve).and_return(nil)
      provider = fake_provider(responses: [unavailable_step, text_response('Never')])
      runner = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock)
      active = true
      allow(runner).to receive(:sleep) { active = false }
      runner.call(context: context, message: 'Hello', dispatch_guard: -> { active })
      expect(provider.requests.size).to eq(1)
    end

    it 'does not retry when settlement fails' do
      durable = Plugent::Assistant::ReplyBudget.new
      allow(durable).to receive(:reserve_attempt).and_return(Struct.new(:attempt_id).new(1))
      allow(durable).to receive(:mark_dispatching).and_return(true)
      allow(durable).to receive(:settle_attempt).and_return(nil)
      provider = fake_provider(responses: [unavailable_step])
      runner = described_class.new(provider: provider, tools: tools, budget: durable, clock: clock)
      expect(runner).not_to receive(:sleep)
      runner.call(context: context, message: 'Hello')
      expect(provider.requests.size).to eq(1)
    end

    it 'keeps pagination mechanics in Agentic definitions and public guidance in the prompt' do
      registry = Plugent::Assistant::Tools::BusinessTools.default_registry(agentic: true)
      descriptions = registry.definitions.to_h { |tool| [tool.name, tool.description] }
      expect(descriptions['search_catalogue']).to include('120', 'next_offset', 'filters_relaxed')
      expect(descriptions['search_shop_knowledge']).to include('160', 'next_body_offset', 'next_offset', 'item_id', 'variant_id')
      expect(descriptions['get_product_details']).to include('next_cursor')
      expect(descriptions['list_catalogue_overview']).to include('next_page')
      prompt = Plugent::Assistant::Agent::AgenticTurn::INSTRUCTIONS
      descriptions.each_key { |name| expect(prompt).not_to include(name) }
    end

    it 'keeps language choice model-led and prior private prose out of the request' do
      provider = fake_provider(responses: [text_response('Of course.')])
      described_class.new(provider: provider, tools: tools, budget: budget, clock: clock, logger: Logger.new(logs)).call(context: context, message: 'দয়া করে reply in English',
                                                      history: [{ role: 'user', content: 'OTP 123456' }])
      prompt = provider.requests.sole.messages.map(&:content).join
      expect(prompt).not_to include('Preferred language:', 'OTP 123456')
      expect(prompt).to include('reply in English')
    end

    it 'never lets a tool choose one of competing destinations or invent a missing location' do
      received = []
      tools.register(name: 'get_delivery_fee', description: 'Read rates', parameters: Plugent::Assistant::Tools::GetDeliveryFee::SCHEMA) do |arguments:, **|
        received << arguments['location']
        { ok: true, data: { configured: false } }
      end
      ['Chattogram or Banani DNCC?', 'Shipping?', 'Chattogramish', 'To Chattogram please'].each do |question|
        call = build_call(id: 'd', name: 'get_delivery_fee', arguments: { 'location' => 'Chattogram' })
        preview(fake_provider(responses: [tool_response([call]), text_response('Checking rates')]), question)
      end
      expect(received).to eq([nil, nil, nil, 'Chattogram'])
    end

    it 'rechecks quote dependencies without presenting them as verified sources' do
      tools.register(name: 'calculate_quote', description: 'Read totals', parameters: { type: 'object', properties: {} }) do
        { ok: true, data: { subtotal_bdt: '75.50', total_bdt: '79.00', lines: [{ item_id: 3 }] }, internal_meta: { offer: 42 } }
      end
      call = build_call(id: 'q', name: 'calculate_quote', arguments: {})
      result = preview(fake_provider(responses: [tool_response([call]), text_response('Preview')]), 'Quote for two')
      expect(result[:sources]).to be_empty
      expect(result[:evidence_dependencies]).to contain_exactly(include(kind: 'cart_offer', id: 42), include(kind: 'delivery_policy_absent', item_ids: [3]))
    end

    it 'protects direct preview calls and does not pass sensitive spans to a provider' do
      provider = fake_provider(responses: [text_response('What finish?')])
      expect(preview(provider, 'OTP ৬৪৫২৮১')[:reason_code]).to eq('preview_private_input')
      expect(provider.requests).to be_empty
      preview(provider, 'Etched glass? ০১৭ ০০ ১২৩৪৫৬')
      expect(provider.requests.sole.messages.last.content).to eq('Etched glass? [omitted]')
    end

    it 'allows natural multilingual replies without a terminal plan or legacy classifier' do
      ['🙂', 'আর?', 'Are you AI?', 'delivery niye complaint'].each do |question|
        provider = fake_provider(responses: [text_response('জি, বলুন।')])
        result = preview(provider, question)
        expect(result).to include(reply_text: 'জি, বলুন।', reason_code: 'agentic_model_text', sources: [], observed: {})
        expect(Plugent::Assistant::TurnResult.rememberable?(result)).to be(false)
        expect(provider.requests.sole.tools.map(&:name)).to match_array(tools.names)
      end
    end

    it 'lets the model read published details while excluding raw inventory and internal references' do
      call = build_call(id: 'r', name: 'get_product_details', arguments: { 'item_id' => 101 })
      provider = fake_provider(responses: [tool_response([call]), text_response('The fabric is cotton.')])
      expect(preview(provider, 'What is it made from?')[:reply_text]).to eq('The fabric is cotton.')
      payload = JSON.parse(provider.requests.last.messages.last.content)
      expect(payload.dig('data', 'item', 'stock_state')).to eq('in_stock')
      expect(payload.dig('data', 'item')).not_to have_key('stock')
      expect(payload.keys).to match_array(%w[ok data])
    end

    it 'keeps cross-shop tool data out of the following request' do
      tools.register(name: 'other_read', description: 'Read', parameters: { type: 'object', properties: {} }) do
        { ok: true, data: { text: 'foreign data' }, sources: [{ account_id: 8 }] }
      end
      call = build_call(id: 'x', name: 'other_read', arguments: {})
      provider = fake_provider(responses: [tool_response([call]), text_response('I could not check that.')])
      preview(provider, 'Please check.')
      expect(JSON.parse(provider.requests.last.messages.last.content)).to eq('ok' => false, 'error' => 'unavailable')
    end

    it 'reserves a final text round and never executes an extra read after the limit' do
      call = build_call(id: 'r', name: 'get_product_details', arguments: { 'item_id' => 101 })
      provider = fake_provider(responses: [tool_response([call]), tool_response([call])])
      limits = Plugent::Assistant::Agent::Limits.from_env(max_model_rounds: 2)
      result = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock, limits: limits,
                                   logger: Logger.new(logs)).call(context: context, message: 'Details?')
      expect(provider.requests.last.tools).to be_empty
      expect(result.dig(:trace, :tool_calls)).to eq(1)
      expect(result[:outcome]).to eq('safe_fallback')
    end

    it 'rejects a proposed write at dispatch without rejecting the subsequent prose' do
      call = build_call(id: 'w', name: 'create_order', arguments: {})
      provider = fake_provider(responses: [tool_response([call]), text_response('I cannot submit orders.')])
      expect(preview(provider, 'Order it')[:reply_text]).to eq('I cannot submit orders.')
      expect(JSON.parse(provider.requests.last.messages.last.content)['ok']).to be(false)
    end

    it 'uses the shop date across a UTC day boundary without declaring delivery availability' do
      travel_to Time.utc(2026, 1, 1, 23, 45) do
        provider = fake_provider(responses: [text_response('Please check timing.')])
        persona = Plugent::Assistant::ShopPersona.new(shop_name: 'Glass Studio', timezone: 'Asia/Tokyo')
        described_class.new(provider: provider, tools: tools, budget: budget, clock: clock, logger: Logger.new(logs)).call(context: context, message: 'Tomorrow?', persona: persona)
        expect(provider.requests.sole.messages.map(&:content).join).to include('Asia/Tokyo', 'Friday 2026-01-02')
      end
    end

    it 'keeps a payment statement intact and distinguishes rejected tool generation from rate limits' do
      message = 'I have paid, when is collection?'
      provider = fake_provider(responses: [text_response('Please check with the owner.')])
      expect(preview(provider, message)[:reason_code]).to eq('agentic_model_text')
      expect(provider.requests.sole.messages.last.content).to eq(message)

      [[400, 'tool_use_failed'], [429, 'rate_limit_exceeded']].each do |status, code|
        telemetry = { http_status: status, provider_error_code: code, retry_after_seconds: 17 }
        failure = ->(_) { raise Plugent::Assistant::ProviderAdapter::Error.new(status == 429 ? 'provider_quota' : 'provider_unavailable', telemetry) }
        failed = fake_provider(responses: [failure])
        result = preview(failed, message)
        expect(result[:outcome]).to eq('safe_fallback')
        expect(result[:reply_text]).to be_present
        expect(failed.requests.size).to eq(1)
        event = Plugent::Assistant::PreviewDiagnostics.trace(result[:trace])[:events].last
        expect(event).to include(http_status: status, provider_error_code: code, retry_after_seconds: 17)
      end
    end

    it 'gives a visible fallback on empty output or provider failure without legacy recovery' do
      timeout = ->(_) { raise Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout', {}) }
      [timeout, text_response(' ')].each do |step|
        result = preview(fake_provider(responses: [step]), 'hello')
        expect(result[:outcome]).to eq('safe_fallback')
        expect(result[:reply_text]).to be_present
      end
    end
  end

  it 'omits raw buyer marker tool arguments from raw TurnTrace and PreviewDiagnostics', :aggregate_failures do
    marker = 'MARKER-P25A-9F7C2E'
    provider = fake_provider(responses: [
                               tool_response([build_call(id: 'c1', name: 'search_catalogue', arguments: { 'query' => marker })]),
                               text_response({ mode: 'clarify', question: 'item', text: 'Which item do you mean?' }.to_json)
                             ])
    result = described_class.new(provider: provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
                            .call(context: context, message: "Price of #{marker}?")

    tool_event = result.dig(:trace, :events).find { |event| event[:type] == 'tool_call' }
    expect(tool_event).to include(tool: 'search_catalogue', argument_keys: ['query'], status: 'ok')
    expect(result[:trace].to_json).not_to include(marker)
    expect(Plugent::Assistant::PreviewDiagnostics.trace(result[:trace]).to_json).not_to include(marker)
    expect(logs.string).not_to include(marker)
  end

  it 'refunds pre-dispatch reservations when fenced and enforces Barrier 6 post-auth pre-send without HTTP dispatch (F9)', :aggregate_failures do
    ledger = instance_double(Plugent::Assistant::SpendLedger)
    reply_budget = Plugent::Assistant::ReplyBudget.new(redis: nil, ledger: ledger)
    reservation = Plugent::Assistant::SpendLedger::Reservation.new(
      attempt_id: 77, account_id: context.account_id, turn_id: 't1', attempt_no: 1,
      reserved_micro_bdt: 500, period_date: Date.current, period_month: Date.current.strftime('%Y-%m')
    )
    allow(ledger).to receive(:reserve!).and_return(reservation)
    allow(ledger).to receive(:cancel_before_dispatch!).and_return(true)
    allow(ledger).to receive(:settle!)

    allow(ledger).to receive(:mark_dispatching!).and_return(false)
    stub_request(:post, 'https://api.groq.com/openai/v1/chat/completions').to_return(status: 200, body: '{}')
    adapter = Plugent::Assistant::OpenaiCompatible.new(
      key: 'k', model: 'openai/gpt-oss-20b', base_url: 'https://api.groq.com/openai/v1',
      profile_rates: [BigDecimal('0.075'), BigDecimal('0.30')]
    )
    router = Plugent::Assistant::ProviderRouter.new(providers: [adapter])
    lock_key = Plugent::Assistant::PreviewSessionCoordinator.lock_key(account_id: context.account_id, actor_id: 1, session_key: 's')

    real_clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    fenced = described_class.new(provider: router, tools: tools, budget: reply_budget, logger: Logger.new(logs), clock: real_clock)
                            .call(context: context, message: 'Price?', turn_id: 't1', claim_token: 'c1',
                                  session_lock_key: lock_key, dispatch_guard: -> { true })
    expect(fenced).to include(outcome: 'safe_fallback', reason_code: 'attempt_fenced')
    expect(ledger).to have_received(:cancel_before_dispatch!).with(account_id: context.account_id, attempt_id: 77)
    expect(WebMock).not_to have_requested(:post, 'https://api.groq.com/openai/v1/chat/completions')

    claim_active = true
    allow(ledger).to receive(:mark_dispatching!) do |&blk|
      ok = blk.call
      claim_active = false
      ok
    end
    post_auth = described_class.new(provider: router, tools: tools, budget: reply_budget, logger: Logger.new(logs), clock: real_clock)
                               .call(context: context, message: 'Price?', turn_id: 't2', claim_token: 'c2',
                                     session_lock_key: lock_key, dispatch_guard: -> { claim_active })
    expect(post_auth).to include(outcome: 'safe_fallback', reason_code: 'attempt_fenced')
    expect(ledger).to have_received(:settle!).with(hash_including(attempt_id: 77, usage: nil))
    expect(WebMock).not_to have_requested(:post, 'https://api.groq.com/openai/v1/chat/completions')
  end

  it 'reserves follow-up reads and allows a page excluded by the byte limit to be requested again' do
    trace = Plugent::Assistant::Agent::TurnTrace.new(started: 100, timeout_seconds: 20, initial_model: 'test', clock: clock)
    limits = Plugent::Assistant::Agent::Limits.from_env(max_tool_calls: 5, max_tool_result_bytes: 256)
    reader = Plugent::Assistant::Agent::AgenticContext.new(limits, trace) do |name, args|
      trace.next_tool_call!
      trace.record_seen(trace.call_key(name, args))
      case name
      when 'search_catalogue' then { items: [{ id: 91 }, { id: 92 }], truncated: true }
      when 'search_shop_knowledge' then { entries: [{ body: 'a' * 145 }] }
      when 'get_product_details'
        expect(args['item_id']).to eq(73)
        { found: true, item: { id: 73, description: 'b' * 230 } }
      end
    end
    captured = reader.gather('লম্বা নল', { 'selected_item' => { 'id' => 73, 'name' => 'Pipe' } })
    expect(captured.bytesize).to be <= 512
    expect(JSON.parse(captured)).not_to have_key('details')
    expect(trace.tool_calls).to eq(3)
    expect(trace.seen_count(trace.call_key('get_product_details', 'item_id' => 73))).to eq(0)
  end

  it 'rejects expired knowledge even without a publication edit' do
    checker = Plugent::Assistant::Agent::EvidenceRechecker.new
    reader = instance_double(Plugent::AssistantContext)
    allow(reader).to receive(:with_read_access).and_yield(Struct.new(:id).new(7))
    check = lambda do |expiry|
      checker.valid?(context: reader, sources: [], dependencies: [{ kind: 'knowledge_window', until: expiry.to_f }])
    end
    expect(check.call(1.minute.from_now)).to be(true)
    expect(check.call(1.minute.ago)).to be(false)
  end


  it 'respects explicit generation limits and never retries a cutoff past the round limit' do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('PLUGENT_LLM_MAX_OUTPUT_TOKENS').and_return('420')
    limits = Plugent::Assistant::Agent::Limits.from_env(max_model_rounds: 1)
    provider = fake_provider(responses: [text_response('Partial').with(finish_reason: 'length')])
    result = described_class.new(provider: provider, tools: tools, budget: budget, clock: clock, limits: limits,
                                 logger: Logger.new(logs)).call(context: context, message: 'Explain')
    expect(provider.requests.sole.max_output_tokens).to eq(420)
    expect(result[:reason_code]).to eq('output_truncated')
    expect(result[:reply_text]).not_to include('Partial')
    expect(result.dig(:trace, :events)).to include(include(type: 'output_rejected', reason: 'truncated'))
  end

  it 'uses a matching selected variant only for its own policy search and refreshes a replacement item' do
    state = { selected_item: { id: 64, name: 'Resin' }, selected_variant: { id: 16, item_id: 64, options: { "f_#{'a' * 32}" => 'Matte' } } }
    [64, 82].each do |id|
      trace = Plugent::Assistant::Agent::TurnTrace.new(started: 100, timeout_seconds: 20, initial_model: 'test', clock: clock)
      calls = []
      reader = Plugent::Assistant::Agent::AgenticContext.new(Plugent::Assistant::Agent::Limits.from_env(max_tool_calls: 10), trace) do |name, args|
        calls << [name, args]
        { items: [{ id: id }] } if name == 'search_catalogue'
      end
      reader.gather('পরিবর্তনের নিয়ম', state)
      expect(calls[1].last['item_id']).to eq(id)
      expect(calls[1].last['variant_id']).to eq(id == 64 ? 16 : nil)
      expect(calls[2].last['item_id']).to eq(id)
    end
  end

  it 'keeps short ranked sets even after a term cap, but leaves long pages for refinement' do
    [0, 3, 215].each do |size|
      trace = Plugent::Assistant::Agent::TurnTrace.new(started: 100, timeout_seconds: 20, initial_model: 'test', clock: clock)
      calls = []
      reader = Plugent::Assistant::Agent::AgenticContext.new(Plugent::Assistant::Agent::Limits.from_env(max_tool_calls: 10), trace) do |name, args|
        calls << name
        if name == 'search_catalogue'
          { items: (1..[size, 10].min).map { |id| { id: id } }, truncated: size.positive?, next_offset: (10 if size > 10) }
        elsif name == 'get_product_details'
          { found: true, item: { id: args['item_id'] } }
        end
      end
      reader.gather('brass weights', {})
      expect(calls.count('get_product_details')).to eq(size == 3 ? 3 : 0)
      expect(calls.size).to eq(2) if size.zero?
    end
  end

  it 'denies non-Owner and non-preview contexts before any provider request' do
    provider = fake_provider(responses: [])
    runner = described_class.new(provider: provider, budget: budget)
    [['test_chat', :customer], ['web', :owner_preview]].each do |channel, actor|
      other = context.dup
      allow(other).to receive_messages(channel: channel, actor_type: actor)
      expect { runner.call(context: other, message: 'Paper?') }.to raise_error(ArgumentError, 'owner_preview_required')
    end
    expect(provider.requests).to be_empty
  end

  describe 'DSML tool-call markup leak guard' do
    let(:fullwidth_dsml) do
      <<~TEXT
        <｜｜DSML｜｜ calls>
        <｜｜DSML｜｜ invoke name="get_product_details">
        <｜｜DSML｜｜ parameter name="item_id" string="false">77</｜｜DSML｜｜ parameter>
        <｜｜DSML｜｜ parameter name="fields" string="false">["name", "price_bdt", "stock_status"]</｜｜DSML｜｜ parameter>
        </｜｜DSML｜｜ invoke>
        </｜｜DSML｜｜ calls>
      TEXT
    end

    let(:ascii_dsml) do
      '<|DSML|function_calls><|DSML|invoke name="search_catalogue"><|DSML|parameter name="query">gift</|DSML|parameter></|DSML|invoke></|DSML|function_calls>'
    end

    it 'falls back safely when the entire reply is fullwidth DSML markup' do
      provider = fake_provider(responses: [text_response(fullwidth_dsml)])
      runner = described_class.new(provider: provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
      result = runner.call(context: context, message: 'Apnar dokan theke kisu gift suggest koren to!')
      expect(result[:outcome]).to eq('safe_fallback')
      expect(result[:reason_code]).to eq('invalid_output')
      expect(result[:reply_text]).not_to include('DSML')
      rejection = result.dig(:trace, :events)&.find { |event| event[:type] == 'output_rejected' }
      expect(rejection&.dig(:reason)).to eq('unrecognized_format')
      expect(rejection&.dig(:validation_stage)).to eq('agentic_answer')
    end

    it 'falls back safely when the entire reply is ASCII DSML markup' do
      provider = fake_provider(responses: [text_response(ascii_dsml)])
      runner = described_class.new(provider: provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
      result = runner.call(context: context, message: 'Gift idea?')
      expect(result[:outcome]).to eq('safe_fallback')
      expect(result[:reason_code]).to eq('invalid_output')
      expect(result[:reply_text]).not_to include('DSML')
    end

    it 'keeps clean buyer-facing text and strips trailing DSML markup' do
      mixed = "Hawa scarf টি দারুণ উপহার হতে পারে।\n\n<｜DSML｜ invoke name=\"get_product_details\">77</｜DSML｜ invoke>"
      provider = fake_provider(responses: [text_response(mixed)])
      runner = described_class.new(provider: provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
      result = runner.call(context: context, message: 'কোনো গিফট সাজেস্ট করুন')
      expect(result[:outcome]).to eq('answer')
      expect(result[:reply_text]).to eq('Hawa scarf টি দারুণ উপহার হতে পারে।')
      expect(result[:reply_text]).not_to include('DSML')
    end

    it 'leaves normal Bangla and English replies untouched' do
      normal = 'Hawa scarf (৳310) ও Rong tee (৳540) দুটিই স্টকে আছে।'
      provider = fake_provider(responses: [text_response(normal)])
      runner = described_class.new(provider: provider, tools: tools, budget: budget, logger: Logger.new(logs), clock: clock)
      result = runner.call(context: context, message: 'What do you have?')
      expect(result[:outcome]).to eq('answer')
      expect(result[:reply_text]).to eq(normal)
    end
  end
end
