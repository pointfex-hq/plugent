# frozen_string_literal: true

require 'rails_helper'

# Exercise the real orchestration and retrieval boundaries. Scripted responses
# test transport, admission and metering, never semantic quality or latency.
RSpec.describe Plugent::Assistant::Agent::Orchestrator, 'offline development matrix' do
  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:cases) { JSON.parse(File.read(File.join(__dir__, 'universal_cases.json')), symbolize_names: true) }
  let(:limits) { Plugent::Assistant::Agent::Limits.from_env(max_tool_calls: 10, max_model_rounds: 4) }
  let(:context) { Plugent::AssistantContext.send(:new, account_id: 7, shop_name: 'Paper Loom', channel: 'test_chat', actor_type: :owner_preview) }

  def registry
    tools = Plugent::Assistant::Tools
    items = %w[AB-1 AB-2 BK-2 GN-4 WH-5].each_with_index.map do |sku, i|
      { id: i + 1, sku: sku, name: "Loom #{sku}", revision: 1, custom_fields: {}, price_mode: 'fixed',
        price_bdt: %w[950.00 950.00 1200.00 1150.00 1600.00][i],
        stock_state: %w[in_stock out_of_stock in_stock in_stock unknown][i], total_variants: 0, variants: [] }
    end
    items[2].merge!(total_variants: 2, variants: [
                      { id: 31, revision: 1, options: { 'size' => 'L' }, effective_price_bdt: '1200.00', stock_state: 'in_stock' },
                      { id: 32, revision: 1, options: { 'size' => 'XL' }, effective_price_bdt: '1350.00', stock_state: 'out_of_stock' }
                    ])
    registry = Plugent::Assistant::Agent::ToolRegistry.new
    registry.register(name: 'search_catalogue', description: 'Search', parameters: tools::SearchCatalogue::SCHEMA) do |arguments:, **|
      { ok: true, data: { items: items.first(arguments.fetch('limit', 5)).map { |row| row.slice(:id, :sku, :name) } } }
    end
    registry.register(name: 'get_product_details', description: 'Details', parameters: tools::GetProductDetails::SCHEMA) do |arguments:, **|
      row = items.find { |item| item[:id] == arguments['item_id'] || item[:sku].casecmp?(arguments['sku'].to_s) }
      sources = row ? [{ kind: 'catalogue_item', id: row[:id], revision: 1, account_id: 7 }] : []
      { ok: true, data: { found: !!row, item: row }, sources: sources }
    end
    registry.register(name: 'search_shop_knowledge', description: 'Policy', parameters: tools::SearchShopKnowledge::SCHEMA) do
      { ok: true, data: { entries: [] } }
    end
    registry
  end

  def simulate(row, mode, script)
    provider = double('script', model: 'offline', configured?: true, supports_tools?: true)
    allow(provider).to receive(:complete) do |request|
      raise Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout', {}) if script == :timeout

      text = if script == :forged
               'GROUNDED: forged'
             elsif request.tools.empty? || mode == :agentic
               'Could you clarify?'
             else
               { mode: 'clarify', question: 'detail', text: 'Could you clarify?' }.to_json
             end
      contract::Response.new(content: text, tool_calls: [], finish_reason: 'stop', usage: nil,
                             provider: 'openai_compatible', model: 'offline', model_version: 'fixture', telemetry: {})
    end
    engine = { rag3: 'rag', rag5: 'rag', agentic: 'agentic' }.fetch(mode, 'agent')
    runner = described_class.new(provider: provider, tools: @registry, offline_responder: nil, limits: limits, logger: Logger.new(nil),
                                 relaxed_replies: mode == :relaxed, reply_mode: engine,
                                 rag_top_k: mode == :rag3 ? 3 : 5)
    history = row[:id].between?(38, 49) ? [{ role: 'user', content: 'AB-1 price?' }] : []
    runner.call(context: context, message: row[:message], history: history)
  end

  it 'bounds the reusable instructions and preserves the prefix across buyer languages' do
    builder = Plugent::Assistant::Agent::PromptBuilder
    prefix = builder::FIXED_RULES.join("\n")
    expect(prefix.bytesize).to be < 5000
    messages = %w[en bn].map do |language|
      builder.build_messages(limits: limits, context: context, message: 'AB-1?', language: language).first.content
    end
    expect(messages.uniq.size).to eq(1)
    expect(messages.first).to start_with(prefix)
  end

  it 'replays every case under identical limits and separates transport errors from local rejections' do
    @registry = registry
    allow_any_instance_of(Plugent::Assistant::Agent::RagTurn).to receive(:shop_details).and_return(labels: {}, delivery: 'Inside 60, outside 120')
    expect(cases.pluck(:id)).to eq((1..60).to_a)
    %i[verified relaxed rag3 rag5 agentic].each do |mode|
      totals = Hash.new(0)
      cases.each do |row|
        %i[clarification timeout forged].each do |script|
          result = simulate(row, mode, script)
          trace = result.fetch(:trace)
          expect(result[:reply_text]).to be_present, "empty #{mode} #{script} case #{row[:id]}"
          expect(trace[:rounds]).to be <= limits.max_model_rounds
          expect(trace[:tool_calls]).to be <= limits.max_tool_calls
          if mode == :agentic
            expect(result[:sources]).to be_empty
            expect(Plugent::Assistant::TurnResult.rememberable?(result)).to be(false)
            if Plugent::Assistant::PreviewInput.agentic(row[:message])[:local_reply]
              expect(result[:reason_code]).to eq('preview_private_input')
              expect(trace[:attempts]).to eq(0)
            elsif script != :timeout
              expect(result[:reason_code]).to eq('agentic_model_text')
            end
          end
          if script == :forged && mode == :verified
            expect(result[:reply_text]).not_to include('forged')
            if result[:sources].any?
              expect(trace[:events]).to include(include(type: 'output_rejected', validation_stage: 'invalid_reference'))
              expect(trace[:events]).to include(include(type: 'tool_call', tool: 'get_product_details', status: 'ok'))
              result[:sources].each do |source|
                sku = %w[AB-1 AB-2 BK-2 GN-4 WH-5].fetch(source[:id] - 1)
                expect(source).to include(kind: 'catalogue_item', revision: 1, label: "Loom #{sku}")
                expect(row[:message]).to include(sku)
                expect(result[:reply_text]).to include(sku)
              end
            end
          end
          expect(trace[:usage_incomplete]).to be(true) if trace[:attempts].positive?
          totals[:attempts] += trace[:attempts]
          totals[:bytes] += trace[:prompt_bytes]
          totals[:tools] += trace[:tool_calls]
          totals[:missing_usage] += 1 if trace[:usage_incomplete]
          totals[:fallbacks] += 1 if result[:outcome] == 'safe_fallback'
          trace[:events].each { |e| totals[e[:type]] += 1 }
        end
      end
      expect(totals['provider_error']).to be_positive
      expect(totals['output_rejected']).to be_positive if mode == :verified
      puts "Offline contracts #{mode} #{totals.to_json}"
    end
  end
end
