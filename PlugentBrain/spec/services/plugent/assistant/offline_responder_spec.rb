# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::Assistant::OfflineResponder do
  include PlugentPublication
  self.use_transactional_tests = false

  let!(:shop) { create(:account, name: 'Offline Test Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let(:context) { Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner) }
  let(:responder) { described_class.new }

  let!(:hidden_item) do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Hidden Scarf', sku: 'HDN-999',
        status: 'hidden', price_mode: 'fixed', price_bdt: 500, stock: 3
      )
    end
  end
  let!(:multi_price_item) do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      item = Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Multi Tee', sku: 'TEE-404',
        status: 'visible', price_mode: 'fixed', price_bdt: 700, stock: 4
      )
      Plugent::CatalogueVariant.create!(
        account_id: shop.id, catalogue_item: item,
        options: { 'color' => 'black', 'size' => 'M' }, price_bdt: 700, stock: 4
      )
      Plugent::CatalogueVariant.create!(
        account_id: shop.id, catalogue_item: item,
        options: { 'color' => 'white', 'size' => 'L' }, price_bdt: 850, stock: 2
      )
      item
    end
  end
  let!(:selected_variant) do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner) do
      Plugent::CatalogueVariant.where(account_id: shop.id, catalogue_item_id: multi_price_item.id)
                               .find { |v| v.options['color'] == 'white' }
    end
  end

  before do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Midnight Panjabi', sku: 'PNJ-104',
        status: 'visible', price_mode: 'fixed', price_bdt: 1850, stock: 7
      )
      Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Ivory Kurta', sku: 'KRT-202',
        status: 'visible', price_mode: 'fixed', price_bdt: 1200, stock: 0
      )
      Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Artisan Shawl', sku: 'SHW-303',
        status: 'visible', price_mode: 'fixed', price_bdt: 2400, stock: nil
      )
      Plugent::BusinessSetting.create!(
        account_id: shop.id, language: 'bn', tone: 'friendly',
        delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 120
      )
    end
    publish_fixture(shop, owner)
  end

  after do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::KnowledgeEntry.where(account_id: shop.id).delete_all
      Plugent::CatalogueVariant.where(account_id: shop.id).delete_all
      Plugent::CatalogueItem.where(account_id: shop.id).delete_all
      Plugent::BusinessSetting.where(account_id: shop.id).delete_all
    end
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  it 'retains the selected item after an offline SKU answer and resolves the next short question' do
    first = responder.call(context: context, message: 'Price of PNJ-104?', language: 'en')
    state = Plugent::Assistant::Agent::SessionContext.next_state(
      previous: {}, message: 'Price of PNJ-104?', result: first, observed: first[:observed]
    )
    expect(state.dig('selected_item', 'sku')).to eq('PNJ-104')
    follow_up = responder.call(context: context, message: 'etar dam koto?', language: 'banglish', session_state: state)
    expect(follow_up[:reply_text]).to include('1850')
    repeat = 'What is the price of this item again?'
    expect(responder.call(context: context, message: repeat, language: 'en', session_state: state)[:reply_text]).to include('1850')
    expect(responder.call(context: context, message: repeat, language: 'en')).to be_nil
    expect(responder.call(context: context, message: 'Price of this item and delivery?', language: 'en', session_state: state)).to be_nil
  end

  it 'S07-03 answers Bengali with a Latin SKU in Bengali rather than falling back to English' do
    message = 'PNJ-104 দাম কত?'
    detected = Plugent::Assistant::Interpreter.language_for(message)
    expect(detected).to eq('mixed')
    result = responder.call(context: context, message: message, language: detected)
    expect(result).to include(language: 'bn', outcome: 'answer')
    expect(result[:reply_text]).to include('দাম', '1850.00')
  end

  it 'does not quote a fee when policy lookup failed' do
    knowledge = instance_double(Plugent::Assistant::Tools::SearchShopKnowledge, call: { ok: false })
    result = described_class.new(knowledge_tool: knowledge).call(
      context: context, message: 'Sylhet e delivery charge koto?', language: 'banglish'
    )
    expect(result).to be_nil
  end

  describe '20-question offline battery across English, Banglish, and Bangla with zero model calls' do
    it 'answers the 4 exact price queries (SKU and single verified selected_variant)' do
      state = { 'selected_variant' => { 'id' => selected_variant.id, 'item_id' => multi_price_item.id, 'options' => { 'size' => 'L' } } }

      q1 = responder.call(context: context, message: 'Price of PNJ-104?', language: 'en')
      q2 = responder.call(context: context, message: 'PNJ-104 er dam koto?', language: 'banglish')
      q3 = responder.call(context: context, message: 'PNJ-104-এর দাম কত?', language: 'bn')
      q4 = responder.call(context: context, message: 'etar dam koto?', language: 'banglish', session_state: state)

      expect(q1).to include(outcome: 'answer', reason_code: 'offline_verified_answer')
      expect(q1[:reply_text]).to include('1850')
      expect(q2[:reply_text]).to include('1850')
      expect(q3[:reply_text]).to include('1850')
      expect(q4[:reply_text]).to include('850')
      expect(q4[:sources].pluck(:kind)).to include('catalogue_item', 'variant')
    end

    it 'preserves verified availability for mixed SKU and Bangla messages' do
      available = responder.call(context: context, message: 'PNJ-104 স্টকে আছে কি?', language: 'mixed')
      absent = responder.call(context: context, message: 'KRT-202 স্টকে আছে কি?', language: 'mixed')
      expect(available[:reply_text]).to include('স্টকে আছে')
      expect(absent[:reply_text]).to include('স্টকে নেই')
    end

    it 'answers the 4 availability queries without ever exposing numeric stock counts' do
      state = { 'selected_variant' => { 'id' => selected_variant.id, 'item_id' => multi_price_item.id, 'options' => { 'size' => 'L' } } }

      q5 = responder.call(context: context, message: 'Is PNJ-104 in stock?', language: 'en')
      q6 = responder.call(context: context, message: 'KRT-202 স্টকে আছে কি?', language: 'bn')
      q7 = responder.call(context: context, message: 'SHW-303 available?', language: 'banglish')
      q8 = responder.call(context: context, message: 'Is it available?', language: 'en', session_state: state)

      expect(q5[:reply_text]).to include('in stock')
      expect(q5[:reply_text]).not_to include('7')
      expect(q6[:reply_text]).to include('স্টকে নেই')
      expect(q6[:reply_text]).not_to include('0')
      expect(q7[:reply_text]).to include('owner')
      expect(q8[:reply_text]).to include('in stock')
      expect(q8[:reply_text]).not_to include('2')
    end

    it 'answers the 4 unconditional delivery fee queries and rejects conditional/review cases' do
      q9 = responder.call(context: context, message: 'Delivery fee to Banani?', language: 'en')
      q10 = responder.call(context: context, message: 'Sylhet e delivery charge koto?', language: 'banglish')
      q11 = responder.call(context: context, message: 'ধানমন্ডি-এ ডেলিভারি চার্জ কত?', language: 'bn')
      q12 = responder.call(context: context, message: 'Delivery charge to inside Dhaka?', language: 'en')

      expect(q9[:reply_text]).to include('60')
      expect(q10[:reply_text]).to include('120')
      expect(q11[:reply_text]).to include('60')
      expect(q12[:reply_text]).to include('60')
      expect(q9[:sources].pluck(:kind)).to eq(['business_setting'])
    end

    it 'defers all 8 negative controls (bargaining, complaints, corrections, compound, hidden, ambiguous, conditional)' do
      hidden_state = { 'selected_item' => { 'id' => hidden_item.id } }
      negatives = [
        ['last price?', 'en', nil],
        ['PNJ-104 er dam koto? ager order ta chera ashche!', 'banglish', nil],
        ['PNJ-104 dam kom hobe?', 'banglish', nil],
        ['Actually I want the other one, price?', 'en', nil],
        ['Price?', 'en', hidden_state],
        ['PNJ-104 price and delivery fee to Dhaka?', 'en', nil],
        ['Price of TEE-404?', 'en', nil],
        ['Delivery fee to Savar?', 'en', nil]
      ]

      results = negatives.map { |msg, lang, st| responder.call(context: context, message: msg, language: lang, session_state: st) }
      expect(results).to all(be_nil)
    end
  end

  it 'answers verified offline queries via Orchestrator during provider pause with zero HTTP calls and zero spend' do
    unconfigured = Plugent::Assistant::ProviderRouter.new(providers: [])
    budget = instance_double(Plugent::Assistant::ReplyBudget)
    orchestrator = Plugent::Assistant::Agent::Orchestrator.new(provider: unconfigured, budget: budget)

    result = orchestrator.call(context: context, message: 'PNJ-104 er dam koto?')
    expect(result).to include(outcome: 'answer', reason_code: 'offline_verified_answer')
    expect(result[:reply_text]).to include('1850')
    expect(result[:sources].pluck(:kind)).to eq(['catalogue_item'])
    expect(result.dig(:trace, :rounds)).to eq(0)
  end

  it 'withholds offline delivery fee when a Bangla delivery policy applies and preserves fee for unrelated items (F2)', :aggregate_failures do
    item_a, item_b = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::BusinessSetting.find_by!(account_id: shop.id).update!(
        delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 120
      )
      a = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Nila', sku: 'OFF-A',
                                         status: 'visible', price_mode: 'fixed', price_bdt: 1550, stock: 5)
      b = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Megh', sku: 'OFF-B',
                                         status: 'visible', price_mode: 'fixed', price_bdt: 900, stock: 5)
      [a, b]
    end
    bangla_policy = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::KnowledgeEntry.create!(
        account_id: shop.id, kind: 'delivery', title: 'ডেলিভারি ছাড়',
        body: '২টির বেশি নিলে ডেলিভারি ফ্রি।', active: true, private_entry: false, catalogue_item: item_b
      )
    end
    publish_fixture(shop, owner)

    expect(responder.call(context: context, message: 'Sylhet e delivery charge koto?', language: 'banglish')).to be_nil
    selected_a = { 'selected_item' => { 'id' => item_a.id, 'name' => 'Nila' } }
    ok = responder.call(context: context, message: 'Sylhet e delivery charge koto?', language: 'banglish', session_state: selected_a)
    expect(ok[:reply_text]).to include('120')
    expect(ok[:evidence_dependencies]).to include(hash_including('kind' => 'delivery_policy_absent', 'item_ids' => [item_a.id]))

    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { bangla_policy.update!(catalogue_item: nil) }
    publish_fixture(shop, owner)
    expect(responder.call(context: context, message: 'Sylhet e delivery charge koto?', language: 'banglish', session_state: selected_a)).to be_nil
  end
end
