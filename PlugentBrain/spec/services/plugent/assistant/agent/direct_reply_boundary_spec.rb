# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::DirectReplyBoundary do
  it 'MC-02/03 blocks unsupported compatibility and medical suitability in three languages' do
    ['It fits perfectly.', 'It holds the charger.', 'It is safe for fungal acne.',
     'এটা ফিট হবে।', 'এটা ব্রণের জন্য নিরাপদ।', 'eta fit hobe.'].each do |text|
      expect(described_class.seller_claim?(text)).to be(true), text
    end
  end

  it 'MC-02/03 keeps narrowly scoped uncertainty useful while screening appended assertions' do
    ['I cannot confirm whether it fits.', 'I cannot confirm it is safe for fungal acne.'].each do |text|
      expect(described_class.seller_claim?(text)).to be(false), text
    end
    expect(described_class.seller_claim?('I cannot confirm whether it fits, but it holds the charger.')).to be(true)
  end
end
