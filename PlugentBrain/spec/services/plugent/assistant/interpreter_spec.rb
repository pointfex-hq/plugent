# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Interpreter do
  def interpret(text, context: {}, event: 'text')
    described_class.call(message: { text: text, event: event, locale: 'en' }, context: context)
  end

  it 'returns price and delivery actions in the order requested' do
    context = { verified_area: 'Rajshahi city' }
    actions = interpret('What is the price of P2-DHK-TAN and what is the delivery fee?', context: context)

    expect(actions.map(&:type)).to eq(%i[find_product quote_delivery])
    expect(actions.map(&:fields)).to match(
      [a_hash_including(intent: 'price', query: 'p2-dhk-tan'), { intent: 'delivery', zone_alias: 'Rajshahi city' }]
    )
    expect(described_class.valid_actions?(actions, context: context)).to be true
  end

  it 'reuses a verified area only for a delivery follow-up without a new destination' do
    context = { remembered_area: 'Rajshahi city' }

    fee = interpret('What is the delivery fee?', context: context).sole
    correction = interpret('What is the delivery fee to Banani DNCC instead?', context: context).sole
    unresolved = interpret('What is the delivery fee to an unlisted district?', context: context).sole

    expect(fee.fields).to include(zone_alias: 'Rajshahi city')
    expect(correction.fields).to include(zone_alias: 'Banani DNCC')
    expect(unresolved.fields).to eq(intent: 'delivery')
  end

  it 'uses the confirmed variant for a follow-up and yields to explicit options or SKU' do
    context = { item_id: 81, variant_id: 175, trusted_item: true }
    follow_up = interpret('Is it in stock?', context: context).sole
    new_size = interpret('Is it in XL size?', context: context).sole
    new_sku = interpret('Is P2-DHK-TAN in stock?', context: context).sole

    expect(follow_up).to have_attributes(type: :check_variant, fields: a_hash_including(item_id: 81, variant_id: 175, intent: 'variant_stock'))
    expect(new_size).to have_attributes(type: :check_variant, fields: a_hash_including(item_id: 81, variant_options: { size: 'xl' }))
    expect(new_size.fields).not_to have_key(:variant_id)
    expect(new_sku.fields).to include(intent: 'stock', query: 'p2-dhk-tan')
    expect(new_sku.fields).not_to have_key(:item_id)
  end

  it 'proposes a terminal handoff for payment proof and an explicit staff request' do
    payment = interpret('Paid via bKash, what is the price of P2-DHK-TAN?').sole
    human = interpret('I want a real person before I buy this.').sole

    expect(payment).to have_attributes(type: :request_handoff, fields: { intent: 'payment_proof' })
    expect(human).to have_attributes(type: :request_handoff, fields: { intent: 'human' })
  end

  it 'rejects malformed messages and unsupported events' do
    expect(described_class.call(message: 'unstructured', context: {})).to eq([])
    [nil, {}, '', ' ', "price\0", "\xFF".dup.force_encoding(Encoding::UTF_8), 'a' * 2001].each do |input|
      expect(interpret(input)).to eq([])
    end
    expect(interpret('price', context: nil)).to eq([])
    expect(interpret('price', event: 'reaction')).to eq([])
  end

  it 'rejects unknown fields and types, out-of-context references and excessive actions' do
    actions = interpret('Is it in stock?', context: { item_id: 81, variant_id: 175, trusted_item: true })
    valid_context = { item_id: 81, variant_id: 175 }
    expect(described_class.valid_actions?(actions, context: valid_context)).to be true
    expect(described_class.valid_actions?(actions, context: { item_id: 81, variant_id: 176 })).to be false
    expect(described_class.valid_actions?(actions * 5, context: valid_context)).to be false

    action = actions.sole
    foreign_shop = action.with(fields: action.fields.merge(account_id: 2))
    unknown_type = action.with(type: :write_order)
    invalid_field = action.with(fields: action.fields.merge(item_id: '81'))
    [foreign_shop, unknown_type, invalid_field].each do |invalid|
      expect(described_class.valid_actions?([invalid], context: valid_context)).to be false
    end
  end

  describe 'GroundedReply action validation' do
    it 'rejects the entire action list before retrieval when a product reference is outside the conversation' do
      interpreter = described_class
      proposed = interpreter.call(
        message: { text: 'Is it in stock and what is the delivery fee?', event: 'text', locale: 'en' },
        context: { item_id: 82, trusted_item: true }
      )
      expect(proposed.map(&:type)).to eq(%i[find_product quote_delivery])
      allow(interpreter).to receive(:call).and_return(proposed)

      actor = instance_double(User)
      account = instance_double(Account, name: 'Fictional shop')
      budget = instance_double(Plugent::Assistant::ReplyBudget, rate: nil)
      retrieval = instance_double(Plugent::Assistant::Retrieval)
      allow(Plugent::ShopContext).to receive(:with).and_yield(account)
      service = Plugent::Assistant::GroundedReply.new(account_id: 72, actor: actor, budget: budget, retrieval: retrieval)

      result = service.call(message: 'Is it in stock and what is the delivery fee?', customer_key: SecureRandom.uuid,
                            context: { item_id: 81, trusted_item: true, verified_area: 'Rajshahi city' })

      expect(result).to include(outcome: 'safe_fallback', reason_code: 'invalid_interpretation', sources: [])
      expect(result.fetch(:metrics)).to include(call_count: 0)
    end
  end
end
