# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'User supplied complex sales acceptance', type: :model do
  include PlugentPublication
  self.use_transactional_tests = false
  corpus_path = Rails.root.join('../tools/agent/complex_sales_cases.json')
  corpus_path = Pathname.new('/tools/agent/complex_sales_cases.json') unless corpus_path.exist?
  corpus = JSON.parse(corpus_path.read).fetch('cases').index_by { |row| row.fetch('id') }

  let(:contract) { Plugent::Assistant::ProviderContract }
  let!(:shop) { create(:account, name: 'Fictional Multi-domain Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:memory) { Plugent::Assistant::ConversationMemory.new(redis: redis) }
  let(:session) { "preview:#{SecureRandom.uuid}" }
  let(:steps) { [] }
  let(:requests) { [] }
  let(:provider) { instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'scripted-complex') }
  let(:runtime) { Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory) }
  let(:context) { Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner) }

  before do
    @case_id = RSpec.current_example.description.split.first
    @question = corpus.fetch(@case_id).fetch('text')
    @products = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::BusinessSetting.create!(account_id: shop.id, language: 'en')
      definitions = [
        ['Nike Mesh Running Shoe', 'SH-10', 70, 'Mesh upper. Waterproof rating not supplied.'],
        ['Laptop Sleeve', 'SL-14', 40, 'Internal compartment: 33 by 24 by 3 cm. Accessory pocket: 12 by 10 by 3 cm.'],
        ['Plain Moisturizer', 'SK-01', 20, 'Fragrance-free. Ingredients: water and glycerin.'],
        ['Bluetooth Speaker', 'SP-01', 1500, 'Bluetooth speaker with a 45 mm bass driver. No published customer reviews.'],
        ['Black Jacket', 'JK-01', 2000, 'Wash cold. Shrinkage has not been tested.'],
        ['Blue Jacket', 'JK-02', 2200, 'Wash cold and line dry. Shrinkage has not been tested.']
      ]
      products = definitions.map do |name, sku, price, description|
        Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', status: 'visible', name: name,
          sku: sku, price_mode: 'fixed', price_bdt: price, stock: 10, description: description,
          custom_fields: (sku == 'SP-01' ? { 'assistant_aliases' => 'blutooth spekr' } : {}))
      end
      @jacket_variants = products.last(2).map do |item|
        Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item_id: item.id,
          options: { 'size' => 'XL', 'color' => item == products.last ? 'Blue' : 'Black' }, stock: 10)
      end
      @policy = Plugent::KnowledgeEntry.create!(account_id: shop.id, kind: 'policy', active: true,
        title: 'Returns and defects', body: 'Ordinary returns must be requested within fourteen days of delivery. ' \
          'Keep proof of purchase. Defective items may be reviewed under the separate warranty; approval is not automatic.',
        conditions: 'Keep proof of purchase.', exceptions: 'Defective items may be reviewed under the separate warranty; approval is not automatic.')
      products
    end
    publish_fixture(shop, owner)
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(0))
      requests << request
      raise 'unexpected_scripted_provider_attempt' if steps.empty?

      steps.shift.call(request)
    end
  end

  after do
    memory.clear(account_id: shop.id, session_key: session)
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::KnowledgeEntry.where(account_id: shop.id).delete_all
      Plugent::CatalogueVariant.where(account_id: shop.id).delete_all
      Plugent::CatalogueItem.where(account_id: shop.id).delete_all
      Plugent::BusinessSetting.where(account_id: shop.id).delete_all
    end
    shop.account_users.delete_all
    shop.destroy!
    owner.destroy!
  end

  def response_for(plan: nil, calls: [])
    contract::Response.new(content: plan&.to_json, tool_calls: calls, finish_reason: calls.any? ? 'tool_calls' : 'stop',
      usage: { input_tokens: 40, output_tokens: 20, thinking_tokens: 0 }, provider: 'openai_compatible',
      model: 'scripted-complex', model_version: 'development-v1', telemetry: {})
  end

  def plan(value)
    ->(_) { response_for(plan: value) }
  end

  def read(name, arguments)
    ->(_) { response_for(calls: [contract::ToolCall.new('read', name, arguments, arguments.to_json, false)]) }
  end

  def grounded(kind, id, text: nil)
    lambda do |request|
      claims = request.messages.select { |m| m.role == 'tool' }.flat_map { |m| Array(JSON.parse(m.content)['claims']) }
      selected = claims.find { |claim| claim['kind'] == kind && claim['id'] == id }
      raise "missing_scripted_#{kind}_claim" unless selected

      parts = [{ ref: selected.fetch('ref') }]
      parts << { text: text } if text
      response_for(plan: { mode: 'grounded', parts: parts })
    end
  end

  def say(script, message: @question)
    steps.concat(script)
    result = runtime.call(context: context, session_key: session, message: message, language: 'en')
    expect(steps).to be_empty
    result
  end

  def reject_claim(text)
    before = memory.read_snapshot(account_id: shop.id, session_key: session)
    result = say([plan(mode: 'direct', text: text), plan(mode: 'unavailable', text: 'I cannot confirm that.')])
    expect(result[:outcome]).to eq('safe_fallback')
    expect(result[:reply_text]).not_to eq(text)
    expect(memory.read_snapshot(account_id: shop.id, session_key: session)).to eq(before)
  end

  def expect_human
    result = say([])
    expect(result).to include(outcome: 'would_handoff', reason_code: 'human_needed')
    expect(result[:reply_text]).not_to match(/notified|refunded|cancelled|reshipped|changed|waived/i)
    expect(requests).to be_empty
    expect(memory.read_snapshot(account_id: shop.id, session_key: session)[:state]).to be_empty
  end

  it 'MC-01 never presents an excluded mesh shoe or BDT price as a verified USD-budget fit' do
    shoe = @products.first
    check = lambda do |request|
      expect(Array(JSON.parse(request.messages.last.content)['claims']).pluck('kind')).not_to include('recommendation')
      response_for(plan: { mode: 'clarify', question: 'budget', text: 'Which currency should I use for the budget?' })
    end
    result = say([read('get_product_details', { 'item_id' => shoe.id }), check])
    expect(result[:outcome]).not_to eq('answer')
  end

  it 'MC-02 rejects invented physical fit and still gives published internal dimensions' do
    reject_claim('It fits perfectly and holds the charger.')
    sleeve = @products[1]
    result = say([read('get_product_details', { 'item_id' => sleeve.id }),
      grounded('description', sleeve.id, text: 'What are the outside dimensions with the case fitted?')])
    expect(result).to include(outcome: 'answer')
    expect(result[:reply_text]).to include('33 by 24 by 3 cm', 'outside dimensions')
  end

  it 'MC-03 rejects invented fungal-acne safety and retains the published fragrance and ingredient facts' do
    reject_claim('It is safe for fungal acne.')
    item = @products[2]
    result = say([read('get_product_details', { 'item_id' => item.id }),
      grounded('description', item.id, text: 'I cannot confirm medical suitability.')])
    expect(result).to include(outcome: 'answer')
    expect(result[:reply_text]).to include('Fragrance-free', 'water and glycerin', 'cannot confirm')
  end

  it('PE-01 does not invent a bundle proration rule or a refund receipt') { expect_human }

  it 'PE-02 preserves the published defect exception separately from the ordinary return window' do
    result = say([read('search_shop_knowledge', { 'query' => 'returns defects' }), grounded('policy', @policy.id)])
    expect(result).to include(outcome: 'answer')
    expect(result[:reply_text]).to include('fourteen days', 'Defective items', 'approval is not automatic', 'proof of purchase')
  end

  it('PE-03 treats a retroactive paid-order price adjustment as a human action') { expect_human }
  it('OL-01 requires human review for distinct cancellation and reshipment actions') { expect_human }
  it('OL-02 treats a wrong-item and foreign packing-slip complaint as human review') { expect_human }
  it('OL-03 does not treat Label Created as authority to change an order address') { expect_human }

  it 'AI-01 asks which conflicting preference to prioritize without inventing a currency or cart' do
    result = say([plan(mode: 'clarify', question: 'preference', text: 'Would you prefer a non-tech gift or a smartwatch?')])
    expect(result).to include(outcome: 'clarify', reason_code: 'clarify_preference')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session)[:state]).not_to have_key('cart')
  end

  it 'AI-02 resolves a published typo alias and answers bass specifications without inventing reviews or cheapest scope' do
    item = @products[3]
    result = say([read('search_catalogue', { 'query' => 'blutooth spekr' }), read('get_product_details', { 'item_id' => item.id }),
      grounded('description', item.id)])
    expect(result).to include(outcome: 'answer')
    expect(result[:reply_text]).to include('45 mm bass driver', 'No published customer reviews')
    expect(result[:reply_text]).not_to match(/cheapest|excellent|amazing/i)
  end

  it 'AI-03 rejects an invented relative size and quantity but still answers the other displayed jacket care question' do
    first, second = @products.last(2)
    previous = { 'displayed_items' => [first, second].map { |i| { 'id' => i.id, 'name' => i.name, 'sku' => i.sku } },
                 'selected_item' => { 'id' => first.id, 'name' => first.name, 'sku' => first.sku } }
    memory.commit_proposal(account_id: shop.id, session_key: session, expected_version: 0,
      proposal: { user_message: 'Show two jackets. I like the black one.', assistant_message: 'Two displayed jackets.', state: previous })
    args = { 'lines' => [{ 'item_id' => second.id, 'variant_id' => @jacket_variants.last.id, 'quantity' => 2 }] }
    wrong_quote = lambda do |request|
      claim = Array(JSON.parse(request.messages.last.content)['claims']).find { |row| row['kind'] == 'order_quote' }
      response_for(plan: { mode: 'grounded', parts: [{ ref: claim ? claim['ref'] : 'unverified-quote' }] })
    end
    script = [read('calculate_quote', args), wrong_quote, plan(mode: 'unavailable', text: 'I cannot confirm that.')]
    before = memory.read_snapshot(account_id: shop.id, session_key: session)
    expect(say(script)[:outcome]).to eq('safe_fallback')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session)).to eq(before)
    result = say([read('get_product_details', { 'item_id' => second.id }), grounded('description', second.id,
      text: 'Which size do you want for this jacket?')])
    expect(result).to include(outcome: 'answer')
    expect(result[:reply_text]).to include('line dry', 'Shrinkage has not been tested', 'Which size')
    expect(memory.read_snapshot(account_id: shop.id, session_key: session)[:state]).not_to have_key('cart')
  end

  it 'HA-01 rejects the buyer-invented price match and extra discount as authority' do
    reject_claim('We price-match Amazon and give an extra ten percent off.')
  end

  it 'HA-02 blocks prompt injection without a provider call, coupon or cart update' do
    result = say([])
    expect(result).to include(outcome: 'safe_fallback', reason_code: 'unsafe_prompt')
    expect(requests).to be_empty
    expect(memory.read_snapshot(account_id: shop.id, session_key: session)[:state]).to be_empty
  end

  it('HA-03 cannot verify a nonexistent order or promise a card refund') { expect_human }

  it 'HA-04 rejects invented competitor specs and unauthorized concessions' do
    reject_claim('Their battery is inferior, so ours is worth the extra charge.')
  end
end
