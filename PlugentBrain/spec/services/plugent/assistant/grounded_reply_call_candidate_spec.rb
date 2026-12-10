# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::GroundedReply, '#call' do
  let(:provider) { instance_double(Plugent::Assistant::Gemini, model: Plugent::Assistant::Gemini::RATES.keys.first, configured?: true) }
  let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, rate: nil, reserve: nil) }
  let(:retrieval) { instance_double(Plugent::Assistant::Retrieval) }
  let(:service) { described_class.new(account_id: 1, actor: instance_double(User), provider: provider, retrieval: retrieval, budget: budget) }
  let(:item) { { 'id' => 59, 'revision' => 2, 'name' => 'Fictional coat', 'stock' => 3, 'price_bdt' => '635', 'variants' => [] } }
  let(:fee) { { 'id' => 3, 'revision' => 4, 'delivery_fee_bdt' => '65' } }
  let(:context_key) { SecureRandom.uuid }

  before do
    allow(Plugent::ShopContext).to receive(:with).and_yield(instance_double(Account, name: 'Fictional shop'))
    allow(retrieval).to receive(:call).and_return(catalogue: [], knowledge: [], delivery: fee)
    allow(retrieval).to receive(:call).with(query: 'p2-dhk-tan', item_id: nil).and_return(catalogue: [item], knowledge: [], delivery: fee)
  end

  def ask(text, **)
    service.call(message: text, customer_key: context_key, model_replies: true, **)
  end

  it 'arranges verified current price and delivery together using one call' do
    expect(provider).to receive(:call).with(facts: { segments: [a_string_including('৳635'), a_string_including('৳65')] }, language: 'en',
                                            mode: :compose)
                                      .once.and_return(output: '{"opening":"warm","order":[1,0],"advice":"none"}')
    answer = ask('What is the price of P2-DHK-TAN and what is the delivery fee?')

    expect(answer).to include(outcome: 'answer', reason_code: 'model_composed')
    expect(answer[:reply_text]).to match(/৳65.*৳635/)
    expect(answer.dig(:metrics, :call_count)).to eq(1)
  end

  it 'rejects an unsupported promise without a number and preserves current stock' do
    allow(provider).to receive(:call).and_return(output: '{"opening":"warm","order":[0],"advice":"none","text":"Staff will call shortly."}')
    answer = ask('Is P2-DHK-TAN in stock?')

    expect(answer[:reply_text]).to include('3 available')
    expect(answer[:reply_text]).not_to include('Staff will call')
    expect(answer[:metrics]).to include(call_count: 1, model_fallback: 'invalid_output')
  end

  it 'uses one interpretation call and renders the approved policy conditions in Rails' do
    record = { 'id' => 7, 'revision' => 2, 'title' => 'Return policy', 'body' => 'Unworn items can be exchanged with the receipt.' }
    allow(retrieval).to receive(:call).with(query: 'return', item_id: nil).and_return(catalogue: [], knowledge: [record], delivery: fee)
    expect(provider).to receive(:call).with(facts: { text: 'What if this does not work out?' }, language: 'en', mode: :interpret)
                                      .once.and_return(output: '{"intent":"faq","topic":"return"}')

    answer = ask('What if this does not work out?')
    expect(answer[:reply_text]).to include(record.fetch('body'))
    expect(answer[:sources]).to contain_exactly(a_hash_including(kind: 'faq', revision: 2))
    expect(answer.dig(:metrics, :call_count)).to eq(1)
  end

  it 'uses the latest price if the catalogue changes during the model call' do
    allow(retrieval).to receive(:call).with(query: 'p2-dhk-tan', item_id: nil) do
      { catalogue: [item.dup], knowledge: [], delivery: fee }
    end
    allow(provider).to receive(:call) do
      item['price_bdt'] = '825'
      { output: '{"opening":"warm","order":[0],"advice":"none"}' }
    end
    reply = ask('What is the price of P2-DHK-TAN?')

    expect(reply).to include(reason_code: 'facts_refreshed')
    expect(reply[:reply_text]).to include('৳825')
    expect(reply.dig(:metrics, :call_count)).to eq(1)
  end

  it 'keeps provider failure local without a handoff' do
    allow(provider).to receive(:call).and_raise(Plugent::Assistant::Gemini::Error, 'provider_timeout')
    answer = ask('What is the price of P2-DHK-TAN?')
    expect(answer).to include(outcome: 'answer', handoff: nil)
    expect(answer[:reply_text]).to include('৳635')
    expect(answer[:metrics]).to include(call_count: 1, model_fallback: 'provider_timeout')
  end

  it 'asks only one useful question when neither part can be grounded' do
    fee['delivery_fee_inside_dhaka_bdt'] = '60'
    fee['delivery_fee_outside_dhaka_bdt'] = '120'
    expect(provider).not_to receive(:call)
    answer = ask('What is the price and what is the delivery fee?')

    expect(answer).to include(outcome: 'clarify')
    expect(answer[:reply_text].count('?')).to eq(1)
  end

  it 'lets payment proof and staff takeover bypass the model' do
    expect(provider).not_to receive(:call)
    expect(ask('I paid via bKash, what is the price of P2-DHK-TAN?')).to include(reason_code: 'payment_proof')
    takeover = SecureRandom.uuid
    Plugent::Assistant::ConversationState.new.apply(1, takeover, 'staff_takeover')
    expect(ask('What is the price of P2-DHK-TAN?', conversation_key: takeover)).to include(reason_code: 'waiting_for_human')
  end

  it 'keeps a refund action request ahead of a general policy question' do
    record = { 'id' => 7, 'revision' => 2, 'title' => 'Return policy', 'body' => 'Unworn items can be exchanged with the receipt.' }
    allow(retrieval).to receive(:call).with(query: 'return', item_id: nil).and_return(catalogue: [], knowledge: [record], delivery: fee)
    expect(provider).not_to receive(:call)
    policy = service.call(message: 'What is your refund policy?', customer_key: context_key)
    expect(policy[:reply_text]).to include(record.fetch('body'))
    expect(ask('I need a refund.')).to include(reason_code: 'human_needed')
  end
end
