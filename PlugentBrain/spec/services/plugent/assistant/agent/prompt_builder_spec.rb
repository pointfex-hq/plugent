# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::PromptBuilder do
  it 'S07-10 keeps the instruction prefix identical across shops and languages' do
    a = described_class.build_shop_prompt(Struct.new(:shop_name).new('Fictional A'), nil, nil)
    b = described_class.build_shop_prompt(Struct.new(:shop_name).new('Fictional B'), nil, nil)
    turn_a = described_class.build_turn_prompt('en')
    turn_b = described_class.build_turn_prompt('bn')

    expect(a.split('This shop is').first).to eq(b.split('This shop is').first)
    expect(a).to include('This shop is Fictional A.')
    expect(b).to include('This shop is Fictional B.')
    expect(a).not_to include('detected:')
    expect(b).not_to include('detected:')
    expect(turn_a).to include('detected: en')
    expect(turn_b).to include('detected: bn')
  end
end
