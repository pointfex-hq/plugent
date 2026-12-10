# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ClaimNumbers do
  it 'normalizes Bangla digits, amount suffixes and English or Bangla number words' do
    expect(described_class.call('৳২,০০০ and 2k')).to eq([2000, 2000])
    expect(described_class.call('two thousand and five')).to eq([2005])
    expect(described_class.call('দুই হাজার পাঁচ')).to eq([2005])
    expect(described_class.call('CN-008 costs three hundred')).to eq([300])
  end
end
