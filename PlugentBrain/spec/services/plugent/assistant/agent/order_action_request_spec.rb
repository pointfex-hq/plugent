# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::OrderActionRequest do
  it 'keeps informational policy questions, cart corrections and negated actions out of human actions' do
    ['Can you explain when I can cancel an order?', 'What is the address change policy?',
     'Do not cancel my order', 'Can you recommend a gift?', 'Cancel that cart line',
     'Can you explain how to change my order address?'].each do |text|
      expect(described_class.human_required?(text)).to be(false), text
    end
  end

  it 'routes explicit existing-order changes and foreign packing slips without trusting order existence' do
    ['Can you cancel order 48291?', 'Please reship my missing package', 'Change the address on my order',
     "The packing slip has someone else's name"].each do |text|
      expect(described_class.human_required?(text)).to be(true), text
    end
  end
end
