# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::RagTurn do
  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:context) do
    Plugent::AssistantContext.send(:new, account_id: 7, shop_name: 'Porintfex', channel: 'test_chat', actor_type: :owner_preview)
  end
  let(:limits) { Plugent::Assistant::Agent::Limits.from_env(max_tool_calls: 10) }
  let(:trace) { Plugent::Assistant::Agent::TurnTrace.new(started: 0.0, timeout_seconds: 60, initial_model: 'test-model', clock: -> { 0.0 }) }
  let(:searches) { [] }
  let(:polo) do
    { id: 10, name: 'Pique Polo Shirt', sku: 'TS-303', category: 'T-Shirts', price_mode: 'fixed', price_bdt: '850.00',
      description: 'Cotton pique polo shirt. Smart enough for Fridays.',
      custom_fields: { 'material' => 'Cotton pique', 'f_fit' => 'Regular', 'assistant_aliases' => 'polo' },
      variants: [
        { options: { 'size' => 'M', 'colour' => 'Navy' }, effective_price_bdt: '850.00', stock: 11, stock_state: 'in_stock' },
        { options: { 'size' => 'XXL', 'colour' => 'Navy' }, effective_price_bdt: '950.00', stock: 2, stock_state: 'in_stock' },
        { options: { 'size' => 'XL', 'colour' => 'Green' }, effective_price_bdt: '850.00', stock: 0, stock_state: 'out_of_stock' }
      ] }
  end
  let(:tools) { build_tools }
  let(:details) { ->(_context) { { labels: { 'f_fit' => 'Fit' }, delivery: '৳70 inside Dhaka, ৳130 outside Dhaka' } } }
  let(:rag) { described_class.new(tools: tools, limits: limits, clock: -> { 0.0 }, top_k: 5, details: details) }

  def build_tools
    registry = Plugent::Assistant::Agent::ToolRegistry.new
    registry.register(name: 'search_catalogue', description: 'Search',
                      parameters: Plugent::Assistant::Tools::SearchCatalogue::SCHEMA) do |arguments:, **|
      searches << arguments['query']
      { ok: true, data: { items: arguments['query'].include?('polo') ? [{ id: 10, name: 'Pique Polo Shirt' }] : [] }, sources: [] }
    end
    registry.register(name: 'get_product_details', description: 'Read',
                      parameters: Plugent::Assistant::Tools::GetProductDetails::SCHEMA) do |**|
      { ok: true, data: { found: true, item: polo }, sources: [] }
    end
    registry.register(name: 'search_shop_knowledge', description: 'Knowledge',
                      parameters: Plugent::Assistant::Tools::SearchShopKnowledge::SCHEMA) do |**|
      { ok: true, data: { entries: [{ title: 'Cart discount', body: '10% off from BDT 3000', expires_at: '2027-01-31T17:59:00Z' }] }, sources: [] }
    end
    registry.register(name: 'list_catalogue_overview', description: 'Overview',
                      parameters: Plugent::Assistant::Tools::ListCatalogueOverview::SCHEMA) do |**|
      { ok: true, data: { categories: %w[Panjabi T-Shirts] }, sources: [] }
    end
    registry
  end

  def data_message(messages)
    messages.find { |message| message.role == 'system' && message.content.include?("SHOP DATA\n") }.content
  end

  it 'puts compact published matches, policies and fees in one prompt and records every read', :aggregate_failures do
    data = rag.gather(context: context, message: 'polo shirt e ki ki ache?', history: [], trace: trace)
    messages = rag.messages(persona: nil, context: context, language: 'banglish', history: [], message: 'polo shirt e ki ki ache?', data: data)
    text = data_message(messages)

    expect(text).to include('- Pique Polo Shirt (SKU TS-303, T-Shirts): ৳850')
    expect(text).to include('Available: M Navy, XXL Navy ৳950 (only a few left)', 'Sold out: XL Green')
    expect(text).to include('Material: Cotton pique; Fit: Regular', 'Cotton pique polo shirt.')
    expect(text).to include('- Cart discount: 10% off from BDT 3000 Valid until 2027-01-31.')
    expect(text).to include('Categories: Panjabi, T-Shirts', 'Delivery fee: ৳70 inside Dhaka, ৳130 outside Dhaka')
    expect(text).not_to include('polo,', 'assistant_aliases', '11')
    expect(messages.first.content).to include('friendly, helpful salesperson', 'This shop is Porintfex.')
    expect(messages.last).to have_attributes(role: 'user', content: 'polo shirt e ki ki ache?')
    expect(trace.tool_calls).to eq(4)
    expect(trace.to_h.to_json).not_to include('polo shirt e ki ki ache')
  end

  it 'also searches the previous question for a short follow-up and keeps recent history' do
    history = [{ role: 'user', content: 'polo ache?' }, { role: 'assistant', content: 'Ji, Pique Polo Shirt ache.' }]
    data = rag.gather(context: context, message: 'eta koto?', history: history, trace: trace)
    messages = rag.messages(persona: nil, context: context, language: 'banglish', history: history, message: 'eta koto?', data: data)

    expect(searches).to eq(['eta koto?', 'polo ache?'])
    expect(data_message(messages)).to include('Pique Polo Shirt')
    expect(messages.map(&:role)).to eq(%w[system user assistant system user])
  end

  it 'stays inside the tool-call limit and drops the category list first' do
    small = described_class.new(tools: tools, limits: Plugent::Assistant::Agent::Limits.from_env(max_tool_calls: 2), clock: -> { 0.0 },
                                top_k: 5, details: details)
    data = small.gather(context: context, message: 'polo', history: [], trace: trace)

    expect(trace.tool_calls).to eq(2)
    expect(data[:categories]).to eq([])
    expect(data[:knowledge].size).to eq(1)
    expect(data[:products]).to be_empty
  end

  it 'preserves unknown and incomplete availability and excludes incomplete policies' do
    polo[:variants_truncated] = true
    polo[:variants] << { options: { size: 'XS' }, stock: nil, stock_state: 'unknown' }
    data = rag.gather(context: context, message: 'polo', history: [{ role: 'user', content: 'gift under 200' }], trace: trace)
    expect(searches).to eq(['polo'])
    data[:knowledge].first[:scope_label] = 'T-Shirts'
    text = data_message(rag.messages(persona: nil, context: context, language: 'en', history: [], message: 'polo', data: data))
    expect(text).to include('Stock not recorded: XS', 'Partial variant list', 'Applies to: T-Shirts')
    expect(text).not_to include('Sold out: XS', 'multiply each price')
    expect(rag.payload(instance_double(contract::Response, finish_reason: 'length'), 'en', 100)).to be_nil
    expect(rag.payload(instance_double(contract::Response, finish_reason: 'stop', content: 'Too long'), 'en', 2)).to be_nil
  end

  describe 'buyer budget and recipient' do
    let(:search_calls) { [] }
    let(:items) do
      { 1 => polo.merge(id: 1, name: 'Long Kurti', sku: 'KT-702', category: 'Kurti', custom_fields: { 'f_for' => 'Women' }),
        2 => polo.merge(id: 2, name: 'Noksha Panjabi', sku: 'PJ-101', category: 'Panjabi', custom_fields: { 'f_for' => 'Men' }),
        3 => polo.merge(id: 3, name: 'Canvas Sneakers', sku: 'FW-903', category: 'Footwear', custom_fields: { 'f_for' => 'Unisex' }) }
    end
    let(:filtered) do
      registry = Plugent::Assistant::Agent::ToolRegistry.new
      registry.register(name: 'search_catalogue', description: 'Search',
                        parameters: Plugent::Assistant::Tools::SearchCatalogue::SCHEMA) do |arguments:, **|
        search_calls << arguments
        rows = arguments['query'].to_s.include?('gift') || arguments['query'].nil? ? [1, 2, 3] : []
        { ok: true, data: { items: rows.map { |id| { id: id, name: items[id][:name] } } }, sources: [] }
      end
      registry.register(name: 'get_product_details', description: 'Read',
                        parameters: Plugent::Assistant::Tools::GetProductDetails::SCHEMA) do |arguments:, **|
        { ok: true, data: { found: true, item: items.fetch(arguments['item_id']) }, sources: [] }
      end
      registry
    end
    let(:filtered_rag) { described_class.new(tools: filtered, limits: limits, clock: -> { 0.0 }, top_k: 5, details: details) }

    def names(data) = data[:products].map { |item| item[:name] }

    it 'passes the budget to search and preserves candidates regardless of family relationship', :aggregate_failures do
      data = filtered_rag.gather(context: context, message: 'abbu ke gift dite chai, budget 2000 er moddhe', history: [], trace: trace)
      text = data_message(filtered_rag.messages(persona: nil, context: context, language: 'banglish', history: [],
                                                message: 'gift', data: data))

      expect(search_calls.first).to include('max_price_bdt' => 2000, 'limit' => 5)
      expect(names(data)).to eq(['Long Kurti', 'Noksha Panjabi', 'Canvas Sneakers'])
      expect(text).to include('Products matching this question (up to ৳2000):')
      expect(text).to start_with('The buyer writes Banglish. Reply in Banglish')
    end

    it 'reads Bangla digits and endings and ignores a recipient when both groups are named', :aggregate_failures do
      women = filtered_rag.gather(context: context, message: 'আম্মুর জন্য gift, ২,৫০০ টাকার মধ্যে', history: [], trace: trace)
      both = described_class.new(tools: filtered, limits: limits, clock: -> { 0.0 }, details: details)
                            .gather(context: context, message: 'bhaiyer ar boner jonno gift', history: [], trace: trace)

      expect(women[:filters]).to eq(max_price_bdt: 2500)
      expect(names(women)).to eq(['Long Kurti', 'Noksha Panjabi', 'Canvas Sneakers'])
      expect(both[:filters]).to eq({})
      expect(names(both)).to eq(['Long Kurti', 'Noksha Panjabi', 'Canvas Sneakers'])
    end

    it 'browses with the filters when the question names no product' do
      data = filtered_rag.gather(context: context, message: 'bhaiyer jonno 1000 takar moddhe kichu', history: [], trace: trace)

      expect(search_calls.last).to eq('limit' => 5, 'max_price_bdt' => 1000)
      expect(names(data)).to eq(['Long Kurti', 'Noksha Panjabi', 'Canvas Sneakers'])
    end
  end

  it 'returns the model text as an unverified answer and nothing for an empty reply', :aggregate_failures do
    reply = instance_double(contract::Response, finish_reason: 'stop', content: "```text\nPolo ache, ৳850.\n```")
    expect(rag.payload(reply, 'banglish', 1500)).to eq(
      outcome: 'answer', reason_code: 'rag_model_text', language: 'banglish', reply_text: 'Polo ache, ৳850.', sources: [], observed: {}
    )
    markdown = instance_double(contract::Response, finish_reason: 'stop', content: "## Polo\n1. **Pique Polo** – ৳850\n__Navy__ ache")
    expect(rag.payload(markdown, 'en', 1500)[:reply_text]).to eq("Polo\n1. Pique Polo – ৳850\nNavy ache")
    expect(rag.payload(instance_double(contract::Response, finish_reason: 'stop', content: '  '), 'en', 1500)).to be_nil
    expect(rag.payload(instance_double(contract::Response, finish_reason: 'stop', content: nil), 'en', 1500)).to be_nil
  end

  it 'reads the mode and product count only from explicit settings' do
    expect(described_class.mode).to eq('agent')
    expect(described_class.top_k).to eq(5)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:[]).with('PLUGENT_REPLY_MODE').and_return('rag')
    allow(ENV).to receive(:fetch).with('PLUGENT_RAG_TOP_K', '5').and_return('50')
    expect(described_class.mode).to eq('rag')
    expect(described_class.top_k).to eq(7)
  end
end
