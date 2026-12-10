# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::KnowledgeText do
  it 'splits numbered, bulleted, sentence and topic changes without splitting a decimal' do
    text = "1. Desk price 25.50. 2. Stool finish oak • Warranty: one year and delivery: pickup\nExchange: ৭ দিন"
    expect(described_class.items(text)).to eq(['Desk price 25.50.', 'Stool finish oak', 'Warranty: one year',
                                             'delivery: pickup', 'Exchange: ৭ দিন'])
  end

  it 'keeps private clauses intact and detects new multilingual and contact wording' do
    private_items = [
      'Vendor rate for the headrest 400', 'Profit on lamp 200', 'Ato labh ache', 'পর্দার কেনার দাম ২০০',
      'ক্রয়মূল্য আটশ', 'Road No. 14, house number 9', '১২৩ Maple Street', 'যোগাযোগ ০১৯০০০০০০০০'
    ]
    expect(private_items).to all(satisfy { |line| described_class.private?(line) })
    expect(described_class.items('Kena dam 500 and warranty: one year')).to eq(['Kena dam 500 and warranty: one year'])
  end
end
