# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::GroundedReply, '#call' do
  let(:provider) { instance_double(Plugent::Assistant::Gemini, model: Plugent::Assistant::Gemini::RATES.keys.first, configured?: true) }
  let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, rate: nil, reserve: nil) }
  let(:retrieval) { instance_double(Plugent::Assistant::Retrieval) }
  let(:service) { described_class.new(account_id: 1, actor: instance_double(User), provider: provider, retrieval: retrieval, budget: budget) }
  let(:item) { { 'id' => 59, 'revision' => 2, 'name' => 'Fictional coat', 'stock' => 3, 'price_bdt' => '635', 'variants' => [] } }
  let(:delivery) { { 'id' => 1, 'revision' => 2, 'delivery_fee_bdt' => '65' } }

  before do
    allow(Plugent::ShopContext).to receive(:with).and_yield(instance_double(Account, name: 'Fictional shop'))
    allow(retrieval).to receive(:call).and_return(catalogue: [], knowledge: [], delivery: delivery)
    allow(retrieval).to receive(:call).with(query: 'p2-dhk-tan', item_id: nil).and_return(catalogue: [item], knowledge: [], delivery: delivery)
  end

  def ask(text, enabled: true)
    service.call(message: text, customer_key: SecureRandom.uuid, model_replies: enabled, tailored_replies: true)
  end

  it 'frames an unfamiliar comparison without changing the price difference or sources' do
    alternative = item.merge('id' => 60, 'name' => 'Fictional jacket', 'price_bdt' => '700')
    allow(retrieval).to receive(:sales).and_return([item, alternative])
    expect(provider).to receive(:call).once.with(facts: hash_including(focus: :comparison), language: 'en', mode: :tailored)
                                      .and_return(output: '{"clauses":["For your budget, {{F1}}","{{F2}}","{{F3}}"],"sources":["F1","F2","F3"]}')

    reply = ask('Compare P2-DHK-TAN and WINTER-02 for a tight budget.')
    expect(reply).to include(outcome: 'answer', reason_code: 'model_tailored')
    expect(reply[:reply_text]).to include('For your budget', '৳635', '৳700', '৳65')
    expect(reply[:sources]).to all(include(kind: 'item'))
  end

  it 'answers a multi-part Banglish question in one model call with verified amounts' do
    expect(provider).to receive(:call).once.with(facts: hash_including(focus: :delivery), language: 'banglish', mode: :tailored)
                                      .and_return(output: '{"clauses":["Budget-er jonno, {{F1}}","Delivery-er jonno, {{F2}}"],"sources":["F1","F2"]}')

    reply = ask('P2-DHK-TAN dam koto ar delivery charge koto?')
    expect(reply).to include(outcome: 'answer', reason_code: 'model_tailored')
    expect(reply[:reply_text]).to include('৳635', '৳65')
    expect(reply.dig(:metrics, :call_count)).to eq(1)
  end

  it 'provides general repair advice and respects handoff priority' do
    expect(provider).not_to receive(:call)

    result = ask('What would a repair estimate for my mixer cost?')
    expect(result).to include(outcome: 'would_handoff', reason_code: 'repair_quote')
    expect(result[:reply_text]).to include('inspection and parts')
    expect(result[:sources]).to be_empty
  end

  it 'checks a named product offer locally and gives its current price without a provider call' do
    allow(retrieval).to receive(:offer).with(hash_including(query: 'p2-dhk-tan')).and_return(catalogue: [item], offer: nil)
    expect(provider).not_to receive(:call)

    result = ask('Have you announced a holiday discount for P2-DHK-TAN?')
    expect(result[:reply_text]).to include('has not announced a matching offer', '৳635')
    expect(result[:sources]).to all(include(kind: 'item'))
    expect(result.dig(:metrics, :call_count)).to eq(0)
  end

  it 'rejects a model-selected policy topic unrelated to the question' do
    allow(provider).to receive(:call).and_return(output: '{"intent":"faq","topic":"payment"}')
    result = ask('How should I hang cork inserts?')

    expect(result[:sources]).to be_empty
    expect(result[:metrics]).to include(model_fallback: 'unrelated_topic', call_count: 1)
  end

  it 'falls back to current facts when model framing repeats' do
    allow(provider).to receive(:call).and_return(
      output: '{"clauses":["Delivery-er jonno, {{F1}}","Delivery-er jonno, {{F2}}"],"sources":["F1","F2"]}'
    )
    result = ask('P2-DHK-TAN er dam ar delivery charge bolben?')

    expect(result[:reply_text]).to include('৳635', '৳65')
    expect(result[:reply_text]).not_to include('Delivery-er jonno')
    expect(result[:metrics]).to include(model_fallback: 'invalid_output', call_count: 1)
  end

  it 'keeps one actionable question in a local clarification in the open tier' do
    result = service.call(message: 'Ar dam bolben?', customer_key: SecureRandom.uuid, open_questions: true)

    expect(result[:outcome]).to eq('clarify')
    expect(result[:reply_text]).to include('Naam ba code bolben?')
    expect(result[:reply_text].count('?')).to eq(1)
  end

  it 'falls back on a provider timeout and remains off by default' do
    expect(provider).to receive(:call).once.and_raise(Plugent::Assistant::Gemini::Error, 'provider_timeout')
    answer = ask('What is the price of P2-DHK-TAN?')
    expect(answer[:reply_text]).to include('৳635')
    expect(answer[:metrics]).to include(call_count: 1, model_fallback: 'provider_timeout')
    expect(ask('What is the price of P2-DHK-TAN?', enabled: false)[:metrics]).to include(call_count: 0)
  end

  context 'when both providers reject the request' do
    let(:provider) do
      Plugent::Assistant::ProviderRouter.new(providers: [gemini, groq], circuit: Plugent::Assistant::ProviderCircuit.new)
    end
    let(:gemini) { Plugent::Assistant::Gemini.new(key: 'fixture', model: 'gemini-3.1-flash-lite') }
    let(:groq) { Plugent::Assistant::Groq.new(key: 'fixture', model: 'openai/gpt-oss-20b') }

    it 'renders the local verified reply with both attempts recorded as one generation' do
      rejection = Plugent::Assistant::ProviderAdapter::Error.new('provider_unavailable', { http_status: 503 })
      expect(gemini).to receive(:call).once.and_raise(rejection)
      expect(groq).to receive(:call).once.and_raise(rejection)

      answer = ask('What is the price of P2-DHK-TAN?')
      expect(answer[:reply_text]).to include('৳635')
      expect(answer[:metrics]).to include(call_count: 1, model_fallback: 'provider_unavailable')
      expect(answer.dig(:metrics, :provider, :attempts)).to match([include(provider: 'gemini'), include(provider: 'groq')])
    end
  end
end
