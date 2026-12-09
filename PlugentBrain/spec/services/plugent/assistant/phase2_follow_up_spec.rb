# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::GroundedReply do
  let(:actor) { instance_double(User, id: 51) }
  let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, rate: nil) }
  let(:account) { instance_double(Account, name: 'Test Store') }
  let(:conversation) { SecureRandom.uuid }
  let(:reply) { described_class.new(account_id: 72, actor: actor, budget: budget) }

  before do
    allow(Plugent::ShopContext).to receive(:with).and_yield(account)
  end

  def ask(message)
    reply.call(message: message, customer_key: 'synthetic-follow-up', conversation_key: conversation)
  end

  it 'offers a human for a Bengali missed visit' do
    answer = ask('মিস্ত্রি আজও আসেননি, কী করব?')

    expect(answer).to include(outcome: 'would_handoff', reason_code: 'human_needed')
    expect(answer.fetch(:handoff)).to include(state: 'waiting_for_human')
  end

  it 'offers a human for an implicit repair visit request without booking anything' do
    answer = ask('Can you arrange a repair person for my kitchen fan?')

    expect(answer).to include(outcome: 'would_handoff', reason_code: 'human_needed')
  end

  it 'distinguishes a service visit fee from courier charges' do
    answer = ask('What is the technician visit fee?')

    expect(answer).to include(outcome: 'clarify', reason_code: 'visit_fee')
    expect(answer.fetch(:reply_text)).to include('service visit fee')
    expect(answer.fetch(:sources)).to be_empty
  end

  it 'offers staff for an order-status question' do
    expect(ask('Where is my parcel now?')).to include(outcome: 'would_handoff', reason_code: 'order_status')
  end

  it 'declines an order-reference lookup without quoting status or opening a handoff' do
    result = ask('আমার অর্ডার কখন আসবে? Order ID ORD-123')

    expect(result).to include(outcome: 'safe_fallback', reason_code: 'order_status', handoff: nil, sources: [])
    expect(result.fetch(:reply_text)).not_to include('ORD-123')
    expect(result.fetch(:metrics)).to include(call_count: 0)
  end

  it 'quotes a verified delivery fee and acknowledges that the timing is unknown' do
    retrieval = instance_double(Plugent::Assistant::Retrieval)
    fee = { 'id' => 1, 'revision' => 1, 'delivery_fee_inside_dhaka_bdt' => '60', 'delivery_fee_outside_dhaka_bdt' => '120' }
    allow(retrieval).to receive(:call).and_return(delivery: fee, knowledge: [], catalogue: [])
    service = described_class.new(account_id: 72, actor: actor, budget: budget, retrieval: retrieval)

    answer = service.call(message: 'How much is delivery outside Dhaka and how many days?',
                          customer_key: 'synthetic-delivery', context: { verified_area: 'Rajshahi city' })

    expect(answer).to include(outcome: 'answer')
    expect(answer.fetch(:reply_text)).to include('৳120', 'can’t confirm an arrival time')
    expect(answer.fetch(:sources)).to contain_exactly(a_hash_including(kind: 'settings', fields_used: ['delivery_fee_outside_dhaka_bdt']))
  end

  it 'answers a COD or advance question from the saved payment FAQ' do
    retrieval = instance_double(Plugent::Assistant::Retrieval)
    faq = { 'id' => 1, 'revision' => 1, 'title' => 'Payment methods', 'body' => 'Cash on delivery is available.' }
    allow(retrieval).to receive(:call).with(query: 'payment', item_id: nil).and_return(knowledge: [faq], catalogue: [])
    service = described_class.new(account_id: 72, actor: actor, budget: budget, retrieval: retrieval)

    answer = service.call(message: 'COD hobe ki? na advance dite hobe?', customer_key: 'synthetic-payment')

    expect(answer).to include(outcome: 'answer')
    expect(answer.fetch(:reply_text)).to include(faq.fetch('body'))
    expect(answer.fetch(:sources)).to contain_exactly(a_hash_including(kind: 'faq'))
  end

  it 'asks which product an unidentified ad offer refers to' do
    answer = ask('এই অফারটা কি এখনো চলছে? ad দেখে message করলাম')

    expect(answer).to include(outcome: 'clarify', reason_code: 'clarify_product')
    expect(answer.fetch(:sources)).to be_empty
  end

  it 'suppresses the reply at the preview rate limit' do
    allow(budget).to receive(:rate).and_return('customer_rate_limited')

    answer = ask('What is the price of DESK-123?')

    expect(answer).to include(outcome: 'suppressed', reason_code: 'customer_rate_limited', reply_text: nil, sources: [])
    expect(answer.fetch(:metrics)).to include(call_count: 0)
  end

  it 'clarifies an unresolved delivery area once per turn before a later handoff' do
    retrieval = instance_double(Plugent::Assistant::Retrieval)
    fee = { 'id' => 1, 'revision' => 1, 'delivery_fee_inside_dhaka_bdt' => '60', 'delivery_fee_outside_dhaka_bdt' => '120' }
    allow(retrieval).to receive(:call).and_return(delivery: fee, knowledge: [], catalogue: [])
    service = described_class.new(account_id: 72, actor: actor, budget: budget, retrieval: retrieval)

    first = service.call(message: 'Savar e delivery hobe? charge koto', customer_key: conversation)
    follow_up = service.call(message: 'What is the delivery fee to Savar?', customer_key: conversation)

    expect(first).to include(outcome: 'clarify', sources: [])
    expect(first.fetch(:reply_text)).not_to include('৳')
    expect(follow_up).to include(outcome: 'would_handoff', reason_code: 'delivery_zone_unresolved', sources: [])
  end

  it 'uses the two products last shown in this conversation' do
    rows = [
      { 'id' => 81, 'revision' => 1, 'name' => 'Oak desk', 'price_bdt' => '1250', 'stock' => 2 },
      { 'id' => 82, 'revision' => 1, 'name' => 'Birch desk', 'price_bdt' => '1550', 'stock' => 4 }
    ]
    retrieval = instance_double(Plugent::Assistant::Retrieval)
    allow(retrieval).to receive(:sales).with(hash_including(intent: 'compare', codes: %w[desk-081 desk-082])).and_return(rows)
    allow(retrieval).to receive(:sales).with(hash_including(intent: 'compare', item_ids: [81, 82])).and_return(rows)
    service = described_class.new(account_id: 72, actor: actor, budget: budget, retrieval: retrieval)
    service.call(message: 'Compare DESK-081 and DESK-082', customer_key: 'pair-owner', conversation_key: conversation)

    answer = service.call(message: 'Compare those two again', customer_key: 'pair-owner', conversation_key: conversation)

    expect(answer).to include(reason_code: 'grounded_sales')
    expect(answer.fetch(:reply_text)).to include('Oak desk', 'Birch desk')
    expect(answer.fetch(:sources).size).to eq(2)
  end
end

RSpec.describe Plugent::Assistant::Router do
  it 'recognizes a catalogue code whose last segment is letters' do
    router = described_class.new

    expect(router.call('What is the price of P2-DHK-TAN?')).to include(intent: 'price', query: 'p2-dhk-tan')
    expect(router.call('Is P2-DHK-TAN in stock?')).to include(intent: 'stock', query: 'p2-dhk-tan')
    expect(router.call('How much for the off-white coat?')).to include(intent: 'price', query: nil)
    expect(router.normalize('delivery to dhk')).to eq('delivery to dhaka')
  end

  it 'keeps a cheaper-product follow-up tied to the remembered item across punctuation' do
    result = described_class.new.call('এটা একটু দামি, কম দামের আর কিছু আছে?', context: { item_id: 81 })

    expect(result).to include(intent: 'cheaper', item_id: 81)
  end

  it 'keeps a budget and category together across punctuation' do
    result = described_class.new.call('আমার budget ৩০০০ টাকা, কোন headphone আছে?')

    expect(result).to include(intent: 'budget', category: 'headphones', limit: 3000)
  end

  it 'carries a named product into a separate stock question' do
    result = described_class.new.call('What is the price of DESK-123 and stock?')

    expect(result.fetch(:parts)).to contain_exactly(
      a_hash_including(intent: 'price', query: 'desk-123'),
      a_hash_including(intent: 'stock', query: 'desk-123')
    )
  end

  it 'keeps the arrival-time question separate from the fee' do
    result = described_class.new.call('What is the delivery fee to Banani DNCC and when will it arrive?')

    expect(result.fetch(:parts)).to contain_exactly(
      a_hash_including(intent: 'delivery', zone_alias: 'Banani DNCC'),
      a_hash_including(intent: 'delivery_eta')
    )
  end

  it 'keeps the explicit colour in a Banglish category search' do
    result = described_class.new.call('lal coat dekhan?')

    expect(result).to include(intent: 'category_search', category: 'coats', color: :red)
  end
end

RSpec.describe Plugent::Assistant::PhotoMatches do
  it 'offers a text alternative at the photo cap without invoking the encoder' do
    encoder = instance_double(Plugent::Assistant::PhotoEncoder)
    budget = instance_double(Plugent::Assistant::ReplyBudget, reserve_photo: 'shop_quota_exceeded')
    matcher = described_class.new(account_id: 72, actor: instance_double(User), encoder: encoder, budget: budget)
    allow(matcher).to receive(:direct_cards).and_return([])

    result = matcher.call('synthetic photo', language: 'en', text: '')

    expect(result).to include(reason_code: 'shop_quota_exceeded', cards: [])
    expect(result.fetch(:reply_text)).to include('photo search limit', 'product name or SKU')
  end
end
