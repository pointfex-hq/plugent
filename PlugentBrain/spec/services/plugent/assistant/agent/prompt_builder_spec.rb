# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::PromptBuilder do
  it 'S07-10 keeps the instruction prefix identical across shops and languages' do
    a = described_class.build_system_prompt(Struct.new(:shop_name).new('Fictional A'), nil, 'en', nil)
    b = described_class.build_system_prompt(Struct.new(:shop_name).new('Fictional B'), nil, 'bn', nil)

    expect(a.split('Shop:').first).to eq(b.split('Shop:').first)
    expect(a).to include('Shop: Fictional A.', 'detected: en')
    expect(b).to include('Shop: Fictional B.', 'detected: bn')
  end
end
