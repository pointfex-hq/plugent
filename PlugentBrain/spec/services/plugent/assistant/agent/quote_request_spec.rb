# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::QuoteRequest do
  let(:line) { { item_id: 8, quantity: 2 } }
  let(:quote) { { items: { 8 => { sku: 'AA-93' }, 9 => { sku: 'BB-45' } }, variants: {}, cart: [line], location: 'Sylhet' } }

  it 'requires a buyer count and binds all selected option values' do
    expect(described_class.new('AA-93 total to Sylhet?', nil).matches?(quote)).to be(false)
    variant = quote.merge(variants: { 7 => { options: { 'size' => 'XL', 'colour' => 'Black' } } },
                          cart: [line.merge(variant_id: 7)])
    expect(described_class.new('2 XL AA-93 to Sylhet', nil).matches?(variant)).to be(false)
    expect(described_class.new('2 Black XL AA-93 to Sylhet', nil).matches?(variant)).to be(true)
  end

  it 'separates numeric option values from buyer quantities and inherits only matching accepted fields' do
    state = { selected_variant: { id: 4, item_id: 8, options: { 'finish' => 'Matte', 'capacity' => '64' } } }
    data = quote.merge(variants: { 7 => { options: { 'finish' => 'Matte', 'capacity' => '128' } } },
                       cart: [line.merge(variant_id: 7)])
    text = '২টা AA-93 ১২৮ to Sylhet'
    expect(described_class.new(text, state).matches?(data)).to be(true)
    expect(described_class.new(text, nil).matches?(data)).to be(false)
    expect(described_class.new('AA-93 128 to Sylhet', state).matches?(data)).to be(false)
    expect(described_class.new(text, { selected_variant: state[:selected_variant].merge(item_id: 9) }).matches?(data)).to be(false)
  end

  it 'binds item, quantity and locality, including Bangla counts' do
    ['Total for 2 AA-93 to Sylhet?', 'two AA-93 Sylhet', 'AA-93 ২টা Sylhet'].each do |text|
      request = described_class.new(text, nil)
      expect(request.matches?(quote)).to be(true)
      expect(request.matches?(quote.merge(cart: [line.merge(quantity: 1)]))).to be(false)
      expect(request.matches?(quote.merge(cart: [line.merge(item_id: 9)]))).to be(false)
    end
    expect(described_class.new('AA-93 Mirpur', nil).matches?(quote)).to be(false)
    expect(described_class.new('Total for 2 AA-93 to Mirpur or Sylhet?', nil).matches?(quote)).to be(false)
    expect(described_class.new('AA-93 ২টা', nil).matches?(quote)).to be(false)
    expect(described_class.new('AA-93 ২টা', nil).matches?(quote.merge(location: nil))).to be(true)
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
    expect(described_class.new('3 AA-93 BB-45 to Sylhet', nil).matches?(quote.merge(cart: cart))).to be(false)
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
end
