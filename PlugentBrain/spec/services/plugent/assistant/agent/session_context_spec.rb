# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::SessionContext do
  it 'reads accepted identity, quantity, locality and language without carrying old prices or expiry' do
    prior = { selected_item: { id: 31, name: 'Reed' }, cart: [{ item_id: 31, quantity: 2, price: 300, expiry: 'old' }],
              quantity: 2, delivery_location: 'Sylhet', preferred_language: 'bn', budget: { amount_bdt: 320, scope: 'confirmed' } }
    state = described_class.sanitize(prior)
    expect(state).to include('quantity' => 2, 'preferred_language' => 'bn', 'delivery_location' => 'sylhet')
    expect(state['cart']).to eq([{ 'item_id' => 31, 'quantity' => 2 }])
    expect(state['budget']).to eq('amount_bdt' => 320, 'scope' => 'unconfirmed')
    expect(described_class.prompt_section(state)).to include('Reed', 'BDT 320', 'sylhet')
    expect(prior[:cart].first[:price]).to eq(300)
  end

  it 'drops invalid identifiers, private addresses and ambiguous localities as a unit' do
    ['Flat 1, Road 2', 'Sylhet or Uttara'].each do |area|
      state = described_class.sanitize(delivery_location: area, selected_item: { id: 0, name: 'Unknown' }, quantity: 3,
                                      preferred_language: 'arbitrary', budget: { amount_bdt: '320' },
                                      cart: [{ item_id: 2, quantity: 1 }, { item_id: 2, quantity: 100 }])
      expect(state).to be_empty
    end
  end

  it 'deduplicates and bounds displayed references without copying arbitrary fields' do
    items = [3, 3, 1, 4, 7].map { |id| { id: id, name: 'Paper', cost: 'hidden' } }
    state = described_class.sanitize(candidate_items: items)
    expect(state['candidate_items'].pluck('id')).to eq([3, 1, 4])
    expect(state.to_json).not_to include('hidden')
    expect(described_class.sanitize(candidate_items: [nil, {}])).to be_empty
  end
end
