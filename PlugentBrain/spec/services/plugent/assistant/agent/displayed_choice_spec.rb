# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::DisplayedChoice do
  let(:items) { [{ 'id' => 11, 'name' => 'First gift' }, { 'id' => 22, 'name' => 'Second gift' }] }
  let(:state) { { 'displayed_items' => items } }

  ['the second one', 'দ্বিতীয়টা', 'দ্বিতীয়টি', 'ditiyo ta', '2nd ta'].each do |message|
    it "S02-07 binds #{message} to the second winning displayed product" do
      reference = described_class.new(message, state)
      expect(reference.item_id).to eq(22)
      expect(reference.allows?(11)).to be(false)
      expect(reference.allows?(22)).to be(true)
    end
  end

  it 'does not treat an unseen search list, a partial invalid list or an out-of-range reference as a choice' do
    [state.except('displayed_items').merge('candidate_items' => items), state.merge('displayed_items' => [items.first, nil]),
     state.merge('displayed_items' => [items.first, items.first])].each do |invalid|
      expect(described_class.new('the second one', invalid).allows?(11)).to be(false)
    end
    expect(described_class.new('the third one', state).allows?(22)).to be(false)
    expect(described_class.new('not the second one', state).allows?(22)).to be(false)
  end

  it 'resolves the other one only when two displayed choices and one accepted selection identify it' do
    expect(described_class.new('the other one', state).item_id).to be_nil
    selected = state.merge('selected_item' => items.last)
    expect(described_class.new('the other one', selected).item_id).to eq(11)
  end

  it 'does not mistake quantity or a second order for a displayed product ordinal' do
    ['two pieces', 'দুইটা', 'this is my second order'].each do |text|
      expect(described_class.new(text, state).requested?).to be(false)
    end
  end
end
