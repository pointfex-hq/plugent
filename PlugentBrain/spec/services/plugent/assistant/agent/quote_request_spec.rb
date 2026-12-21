# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::QuoteRequest do
  let(:line) { { item_id: 8, quantity: 2 } }
  let(:quote) { { items: { 8 => { sku: 'AA-93' }, 9 => { sku: 'BB-45' } }, variants: {}, cart: [line], location: 'Sylhet' } }

  it 'binds item, quantity and locality, including Bangla counts' do
    ['Total for 2 AA-93 to Sylhet?', 'two AA-93 Sylhet', 'AA-93 ২টা Sylhet'].each do |text|
      request = described_class.new(text, nil)
      expect(request.matches?(quote)).to be(true)
      expect(request.matches?(quote.merge(cart: [line.merge(quantity: 1)]))).to be(false)
      expect(request.matches?(quote.merge(cart: [line.merge(item_id: 9)]))).to be(false)
    end
    expect(described_class.new('AA-93 Mirpur', nil).matches?(quote)).to be(false)
    expect(described_class.new('Total for 2 AA-93 to Mirpur or Sylhet?', nil).matches?(quote)).to be(false)
    expect(described_class.new('Total for 2 AA-93 to Mirpur or Sylhet?', nil).matches?(quote.merge(location: nil))).to be(true)
    expect(described_class.new('AA-93 ২টা', nil).matches?(quote)).to be(false)
    expect(described_class.new('AA-93 ২টা', nil).matches?(quote.merge(location: nil))).to be(true)
  end

  it 'does not let the model invent a quantity for a fresh quote' do
    expect(described_class.new('AA-93 to Sylhet total?', nil).matches?(quote)).to be(false)
    saved = { 'selected_item' => { 'id' => 8 }, 'quantity' => 2, 'delivery_location' => 'sylhet' }
    expect(described_class.new('Total again?', saved).matches?(quote)).to be(true)
    expect(described_class.new('Total again?', saved).matches?(quote.merge(cart: [line.merge(quantity: 1)]))).to be(false)
  end

  it 'binds size-only variants to an explicitly published product colour' do
    cart = [line.merge(variant_id: 5)]
    variants = { 5 => { options: { 'size' => 'XL' } } }
    items = { 8 => { sku: 'AA-93', name: 'Black Shirt', product_colour_only: true } }
    data = quote.merge(cart: cart, items: items, variants: variants)
    expect(described_class.new('2 Black XL AA-93 to Sylhet', nil).matches?(data)).to be(true)
    expect(described_class.new('2 Blue XL AA-93 to Sylhet', nil).matches?(data)).to be(false)
    expect(described_class.new('2 Black L AA-93 to Sylhet', nil).matches?(data)).to be(false)
  end

  it 'rejects swapped quantities and preserves unchanged lines on a destination correction' do
    cart = [line, { item_id: 9, quantity: 1 }]
    request = described_class.new('2 AA-93 and 1 BB-45 to Sylhet', nil)
    expect(request.matches?(quote.merge(cart: cart))).to be(true)
    expect(request.matches?(quote.merge(cart: [line.merge(quantity: 1), cart.last.merge(quantity: 2)]))).to be(false)
    state = { 'cart' => cart.map(&:stringify_keys), 'delivery_location' => 'mirpur' }
    follow_up = described_class.new('Actually Sylhet', state)
    expect(follow_up.matches?(quote.merge(cart: cart))).to be(true)
    expect(follow_up.matches?(quote)).to be(false)
    edit = described_class.new('Change AA-93 to 3', state)
    changed = [line.merge(quantity: 3), cart.last]
    expect(edit.matches?(quote.merge(cart: changed, location: 'Mirpur'))).to be(true)
    expect(edit.matches?(quote.merge(cart: changed.take(1), location: 'Mirpur'))).to be(false)
    expect(edit.matches?(quote.merge(cart: changed.reverse, location: 'Sylhet'))).to be(false)
  end

  it 'recovers a complete itemized request with arbitrary published codes only when each count is explicit' do
    data = quote.merge(items: { 8 => { sku: 'Oak_77' }, 9 => { sku: 'R9' } }, cart: [line, { item_id: 9, quantity: 1 }])
    request = described_class.new('Total for 2 Oak_77 and 1 R9 to Sylhet?', nil)
    expect(request.matches?(data)).to be(true)
    expect(request.explicit?(data)).to be(true)
    expect(described_class.new('Total for Oak_77 and R9 to Sylhet?', nil).explicit?(data)).to be(false)
  end

  it 'SALES-J01 adds one explicitly requested new line while preserving every accepted line and count' do
    previous = { 'cart' => [line.stringify_keys], 'delivery_location' => 'sylhet' }
    added = { item_id: 9, quantity: 1 }
    ['Add one BB-45', 'ar ek BB-45 add koren', 'আর এক BB-45 যোগ করুন'].each do |text|
      request = described_class.new(text, previous)
      expect(request.matches?(quote.merge(cart: [line, added]))).to be(true)
      expect(request.matches?(quote.merge(cart: [line.merge(quantity: 3), added]))).to be(false)
      expect(request.matches?(quote.merge(cart: [line, added.merge(quantity: 2)]))).to be(false)
      expect(request.matches?(quote.merge(cart: [added]))).to be(false)
    end
    expect(described_class.new('Do not add one BB-45', previous).matches?(quote.merge(cart: [line, added]))).to be(false)
  end

  it 'checks added variant identity and increments only one explicitly identified accepted line' do
    previous = { 'cart' => [line.stringify_keys], 'delivery_location' => 'sylhet' }
    added = { item_id: 9, variant_id: 55, quantity: 1 }
    wrong_variant = quote.merge(cart: [line, added], variants: { 55 => { options: { 'color' => 'White', 'size' => 'L' } } })
    request = described_class.new('Add one BB-45 Black XL', previous)
    expect(request.matches?(wrong_variant)).to be(false)
    correct = wrong_variant.merge(variants: { 55 => { options: { 'color' => 'Black', 'size' => 'XL' } } })
    expect(request.matches?(correct)).to be(true)
    increase = described_class.new('Add one more AA-93', previous)
    expect(increase.matches?(quote.merge(cart: [line.merge(quantity: 3)]))).to be(true)
    expect(increase.matches?(quote.merge(cart: [line.merge(quantity: 1)]))).to be(false)
    expect(increase.matches?(quote.merge(cart: [line.merge(quantity: 4)]))).to be(false)
  end
end
