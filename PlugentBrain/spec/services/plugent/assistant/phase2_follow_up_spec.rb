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

  [
    'পাখার মেরামতের জন্য শনিবারের একটা স্লট রাখবেন?',
    'ওয়াশিং মেশিন দেখতে কালকের জন্য সিরিয়াল নিতে চাই।',
    'আগের অ্যাপয়েন্টমেন্টটা শুক্রবারে সরিয়ে দেবেন?',
    'বাসায় ফ্রিজ সারানোর জন্য একটা সময় ঠিক করে দিন।'
  ].each do |message|
    it "records a human handoff for #{message}" do
      answer = ask(message)

      expect(answer).to include(outcome: 'would_handoff', sources: [])
      expect(answer.fetch(:handoff)).to include(state: 'waiting_for_human')
      expect(ask('Can you check the price now?')).to include(outcome: 'suppressed', reason_code: 'waiting_for_human')
    end
  end

  it 'routes a request for a shop representative to the waiting state' do
    answer = ask('Could I chat with one of your support representatives?')

    expect(answer).to include(outcome: 'would_handoff', sources: [])
    expect(answer.fetch(:handoff)).to include(state: 'waiting_for_human')
  end

  it 'quotes a published service price by name in a Banglish question' do
    retrieval = instance_double(Plugent::Assistant::Retrieval)
    record = { 'id' => 9, 'revision' => 3, 'kind' => 'service', 'name' => 'Ceiling fan repair', 'price_mode' => 'fixed',
               'price_bdt' => '680', 'variants' => [] }
    allow(retrieval).to receive(:call).with(lexical: 'ceiling fan repair er khoroch koto ·').and_return(catalogue: [record])
    service = described_class.new(account_id: 72, actor: actor, budget: budget, retrieval: retrieval)

    result = service.call(message: 'Ceiling fan repair er khoroch koto?', customer_key: conversation)

    expect(result).to include(outcome: 'answer', handoff: nil)
    expect(result.fetch(:reply_text)).to include('৳680')
    expect(result.fetch(:sources)).to contain_exactly(a_hash_including(kind: 'item', revision: 3))
  end

  it 'distinguishes a service visit fee from courier charges' do
    answer = ask('What is the technician visit fee?')

    expect(answer).to include(outcome: 'clarify', reason_code: 'visit_fee')
    expect(answer.fetch(:reply_text)).to include('service visit fee')
    expect(answer.fetch(:sources)).to be_empty
  end

  it 'uses a verified service SKU when asked for a repair quote' do
    retrieval = instance_double(Plugent::Assistant::Retrieval)
    record = { 'id' => 9, 'revision' => 1, 'kind' => 'service', 'name' => 'Chain replacement', 'price_mode' => 'fixed',
               'price_bdt' => '480', 'variants' => [] }
    allow(retrieval).to receive(:call).with(query: 'svc-009').and_return(catalogue: [record])
    service = described_class.new(account_id: 72, actor: actor, budget: budget, retrieval: retrieval)

    result = service.call(message: 'How much is the repair quote for SVC-009?', customer_key: conversation)

    expect(result).to include(outcome: 'answer', handoff: nil)
    expect(result.fetch(:reply_text)).to include('৳480')
    expect(result.fetch(:sources)).to contain_exactly(a_hash_including(kind: 'item', fields_used: %w[price_bdt name]))
  end

  it 'returns urgent safety instructions when no waiting state could be written' do
    state = instance_double(Plugent::Assistant::ConversationState)
    allow(state).to receive(:apply).and_raise(Redis::CannotConnectError)
    service = described_class.new(account_id: 72, actor: actor, budget: budget, state: state)

    result = service.call(message: 'I smell gas near the stove', customer_key: conversation)

    expect(result).to include(reason_code: 'safety_emergency', handoff: nil)
    expect(result.fetch(:reply_text)).to include('৯৯৯')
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

  it 'finds a code with an attached Bangla particle and recognizes Bangla size labels' do
    router = described_class.new

    expect(router.call('COAT-৮২টির দাম কত?')).to include(intent: 'price', query: 'coat-82')
    expect(router.call('COAT-82 সাইজ এম কত টাকা?')).to include(intent: 'price', variant_options: { size: 'm' })
    expect(router.call('What do you charge for COAT-82 itself?')).to include(intent: 'price', query: 'coat-82')
  end

  it 'keeps explicit variant corrections tied to the recent product' do
    router = described_class.new

    expect(router.call('Na, XL er stock bolben?', context: { item_id: 81 })).to include(
      intent: 'stock', item_id: 81, variant_options: { size: 'xl' }
    )
    expect(router.call('L noy, M dao', context: { item_id: 81 })).to include(
      intent: 'stock', item_id: 81, variant_options: { size: 'm' }
    )
    expect(router.call('Actually, white please', context: { item_id: 81 })).to include(
      intent: 'stock', item_id: 81, variant_options: { color: 'white' }
    )
  end

  it 'uses a corrected delivery area and retains it for a fee-only follow-up' do
    router = described_class.new

    expect(router.call('Actually Rajshahi city', context: { remembered_area: 'Banani DNCC' })).to include(
      intent: 'delivery', zone_alias: 'Rajshahi city'
    )
    expect(router.call('Shudhu courier charge abar koto?', context: { remembered_area: 'Rajshahi city' })).to include(
      intent: 'delivery', zone_alias: 'Rajshahi city'
    )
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
  it 'uses a caption SKU with a verified variant and drops it if it sells out before display' do
    item = instance_double(Plugent::CatalogueItem, id: 91, name: 'Cedar Coat', sku: 'COAT-091', revision: 1,
                            custom_fields: {}, price_bdt: BigDecimal('800'), stock: 6)
    variant = instance_double(Plugent::CatalogueVariant, id: 92, revision: 2, options: { 'size' => 'M', 'color' => 'white' },
                               price_bdt: BigDecimal('850'), stock: nil)
    items = instance_double(ActiveRecord::Relation)
    variants = instance_double(ActiveRecord::Relation)
    encoder = instance_double(Plugent::Assistant::PhotoEncoder)
    matcher = described_class.new(account_id: 72, actor: instance_double(User), encoder: encoder,
                                  budget: instance_double(Plugent::Assistant::ReplyBudget))
    allow(Plugent::ShopContext).to receive(:with).and_yield
    allow(matcher).to receive(:eligible_items).and_return(items)
    allow(items).to receive(:find_by).with(normalized_sku: 'coat-091').and_return(item)
    allow(items).to receive(:find_by).with(id: 91).and_return(item)
    allow(Plugent::CatalogueVariant).to receive(:where).with(account_id: 72, catalogue_item_id: 91).and_return(variants)
    allow(variants).to receive(:order).with(:id).and_return(variants)
    allow(variants).to receive(:limit).with(51).and_return([variant])

    result = matcher.call('bytes', language: 'en', text: 'Please show COAT-091 in white size M')

    expect(result.fetch(:cards)).to contain_exactly(a_hash_including(id: 91, price_bdt: '850.00', stock: nil, requested_size: 'm'))
    allow(variant).to receive(:stock).and_return(0)
    expect(matcher.refresh(result)).to include(outcome: 'clarify', reason_code: 'photo_no_match', cards: [])
  end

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

RSpec.describe Plugent::Assistant::PreviewPolicy do
  let(:settings) { instance_double(Plugent::BusinessSetting, revision: 4, assistant_channel_overrides: { 'test_chat' => { 'photo_matching' => false } }) }

  before do
    allow(settings).to receive(:assistant_flag).with('assistant_enabled', 'test_chat').and_return(true)
  end

  it 'keeps text available when the shop disables photo matching' do
    policy = described_class.new(settings)

    expect(policy.eligible?(4)).to be true
    expect(policy.photo_enabled?).to be false
    expect(policy.eligible?(3)).to be false
  end

  it 'suppresses a completed reply while the global switch is off and resumes when restored' do
    policy = described_class.new(settings)
    payload = { outcome: 'would_handoff', reply_text: 'Synthetic handoff' }

    with_modified_env(PLUGENT_TEST_CHAT_DISABLED: 'true') do
      expect(policy.present(payload, account_id: 72, conversation_key: 'test', expected_revision: 4)).to include(outcome: 'suppressed', reply_text: nil)
    end
    expect(policy.present(payload, account_id: 72, conversation_key: 'test', expected_revision: 4)).to eq(payload)
  end
end
