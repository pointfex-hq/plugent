# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::TerminalPlan do
  let(:context) { instance_double(Plugent::AssistantContext, account_id: 17) }
  let(:message) { 'Suggest something in cotton' }
  let(:history) { [] }
  let(:limits) { Plugent::Assistant::Agent::Limits.from_env }
  let(:plan) { new_turn }
  let(:item) do
    { id: 9, revision: 4, name: 'Loom shirt', price_mode: 'fixed', price_bdt: '80.00', stock: 341, stock_state: 'in_stock',
      custom_fields: { 'material' => '100% Cotton' }, variants: [{ id: 3, revision: 2, options: { 'size' => 'L' },
                                                                   price_bdt: nil, effective_price_bdt: '80.00', stock_state: 'unknown' }] }
  end
  let(:details) do
    { ok: true, data: { found: true, item: item }, sources: [{ id: 9, revision: 4, kind: 'catalogue_item' }] }
  end

  def new_turn
    messages = [Plugent::Assistant::ProviderContract.system_message('test'), *history, Plugent::Assistant::ProviderContract.user_message(message)]
    described_class.new(context: context, language: 'en', messages: messages, limits: limits)
  end

  def attach(payload = details, tool: 'get_product_details', account: 17)
    plan.evidence.attach(tool, payload, account_id: account, byte_limit: 4096).fetch(:claims, [])
  end

  def render(body, turn: plan, tools: 1)
    response = instance_double(Plugent::Assistant::ProviderContract::Response, content: body.to_json, finish_reason: 'stop')
    turn.render(response, tool_calls: tools)
  end

  it 'requires identical typed turn, field, revision, variant and parent identity', :aggregate_failures do
    claim = attach.find { |entry| entry['kind'] == 'price' && entry['item_id'] }
    expect(render({ mode: 'grounded', claims: [claim] })[:reply_text]).to include('৳80.00', 'L')
    changes = { 'kind' => 'fee', 'id' => 9, 'item_id' => 12, 'revision' => 2.0, 'item_revision' => 8, 'ref' => 'made-up' }
    changes.each { |key, value| expect(render({ mode: 'grounded', claims: [claim.merge(key => value)] })).to be_nil }
    expect(render({ mode: 'grounded', claims: [claim] }, turn: new_turn)).to be_nil
    expect(attach(account: 18)).to be_empty
  end

  it 'rejects an earlier price when another authorized read observes a new revision in the same turn' do
    old_price = attach.find { |claim| claim['kind'] == 'price' }
    item.merge!(revision: 5, price_bdt: '90.00')
    details[:sources].first[:revision] = 5
    new_price = attach.find { |claim| claim['kind'] == 'price' }
    expect(render({ mode: 'grounded', claims: [old_price] })).to be_nil
    expect(render({ mode: 'grounded', claims: [new_price] })[:reply_text]).to include('৳90.00')
  end

  it 'keeps authoritative values out of model control and rejects whole plans with unsupported copy' do
    claims = attach
    price = claims.find { |entry| entry['kind'] == 'price' }
    expect(render({ mode: 'grounded', claims: [price], text: 'free delivery today' })).to be_nil
    expect(render({ mode: 'grounded', claims: [price.merge('value' => '0.00')] })).to be_nil
    expect(render({ mode: 'grounded', claims: [price, { 'kind' => 'benefit', 'reason' => 'lasts forever' }] })).to be_nil
    match = claims.find { |entry| entry['kind'] == 'material_match' }
    expect(render({ mode: 'grounded', claims: [match] })[:reply_text]).to eq('A material match — Loom shirt — 100% Cotton')
  end

  it 'cites selected records and distinguishes unknown from out of stock and quote pricing' do
    item.merge!(price_mode: 'quote', price_bdt: nil, stock: 0, stock_state: 'out_of_stock')
    claims = attach
    result = render({ mode: 'grounded', claims: claims.select { |c| c['kind'] == 'availability' || (c['kind'] == 'quote' && !c['item_id']) } })
    expect(result[:reply_text]).to include('availability unknown', 'out of stock', 'Ask the shop for a quote')
    expect(result[:reply_text]).not_to match(/341|0 available/)
    expect(result[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'variant')
  end

  it 'refuses failed tools, unmatched revisions, malformed money and unverified candidate searches' do
    item[:price_bdt] = 80
    item[:variants].first[:effective_price_bdt] = 80
    expect(attach.pluck('kind')).not_to include('price')
    expect(attach(details.merge(ok: false))).to be_empty
    expect(attach(details.merge(sources: [{ kind: 'catalogue_item', id: 9, revision: 3 }]))).to be_empty
    expect(attach(details, tool: 'search_catalogue')).to be_empty
    expect(render({ mode: 'unavailable' })).to include(outcome: 'safe_fallback', sources: [])
  end

  it 'keeps a complete published offer and its date together and revokes ambiguous policy evidence' do
    body = 'Save 10% on orders over ৳2000, excluding clearance.'
    entry = { id: 5, revision: 3, title: 'Weekend offer', body: body, body_complete: true, expires_at: '2026-12-20' }
    read = { ok: true, data: { entries: [entry] }, sources: [entry.slice(:id, :revision).merge(kind: 'faq')] }
    claims = attach(read, tool: 'search_shop_knowledge')
    expect(render({ mode: 'grounded', claims: claims })[:reply_text]).to include(body, '2026-12-20')
    attach(read.merge(data: { entries: [entry], ambiguous: true }), tool: 'search_shop_knowledge')
    expect(render({ mode: 'grounded', claims: claims })).to be_nil
    entry[:body_complete] = false
    expect(attach(read, tool: 'search_shop_knowledge')).to be_empty
  end

  {
    'Hi' => 'Hello!',
    'How are you?' => 'I am doing well!',
    'Why does the moon look bigger near the horizon?' => 'The moon appears larger near the horizon because of an optical illusion.',
    'What does linen feel like?' => 'Linen generally feels cool and crisp.',
    'Which colours pair well with navy?' => 'I like navy with white.',
    'How do penguins stay warm?' => 'Penguins have feathers.'
  }.each do |question, reply|
    context "when asked #{question.inspect}" do
      let(:message) { question }

      it 'admits a direct general reply without tools or citations' do
        expect(render({ mode: 'direct', text: reply }, tools: 0)).to include(outcome: 'answer', reply_text: reply, sources: [])
      end
    end
  end

  context 'when a buyer asks about a particular garment' do
    let(:message) { 'What is the Midnight linen shirt made of?' }

    it 'requires a read even if the proposed answer sounds like general fabric advice' do
      expect(render({ mode: 'direct', text: 'Linen is made from flax.' }, tools: 0)).to be_nil
    end
  end

  context 'when a buyer names a SKU and size' do
    let(:message) { 'Price for WEAVE-09 in size XL?' }

    it 'rejects a genuine read for a different SKU and withholds the price of the L variant' do
      item[:sku] = 'OTHER-02'
      expect(attach).to be_empty
      item[:sku] = 'WEAVE-09'
      expect(attach.pluck('kind')).not_to include('price')
    end
  end

  context 'with an ambiguous follow-up after a seller question' do
    let(:history) { [Plugent::Assistant::ProviderContract.user_message('Is your panjabi linen?')] }
    let(:message) { 'Tell me more' }

    it 'keeps seller context off the direct path and asks a bounded question' do
      expect(render({ mode: 'direct', text: 'Linen feels cool.' }, tools: 0)).to be_nil
      expect(render({ mode: 'clarify', question: 'item' })).to include(reply_text: 'Which product do you mean?', sources: [])
    end
  end
end
