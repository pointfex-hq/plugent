# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::TailoredReply do
  subject(:tailor) { described_class.new(question: 'Which option is easier on my budget?', language: 'en') }

  let(:facts) { ['Fictional desk costs ৳630.', 'Delivery costs ৳60.'] }

  it 'allows tailored framing and relevant general advice with exact facts' do
    output = { clauses: ['For your budget, {{F1}}', 'For delivery, {{F2}}',
                         'If budget matters most, compare the total including delivery.'], sources: %w[F1 F2] }

    expect(tailor.render(output.to_json, facts))
      .to eq('For your budget, Fictional desk costs ৳630. For delivery, Delivery costs ৳60. ' \
             'If budget matters most, compare the total including delivery.')
  end

  it 'rejects a false promise despite valid references and a missing or altered fact' do
    variants = [
      { clauses: ['{{F1}}', '{{F2}}', 'Staff will call shortly.'], sources: %w[F1 F2] },
      { clauses: ['{{F1}} costs ৳900.', '{{F2}}'], sources: %w[F1 F2] },
      { clauses: ['{{F1}}'], sources: %w[F1 F2] },
      { clauses: ['{{F1}}', '{{F2}}'], sources: %w[F1 F3] }
    ]

    variants.each { |plan| expect(tailor.render(plan.to_json, facts)).to be_nil }
  end

  it 'rejects malformed output and advice unrelated to the customer question' do
    plan = { clauses: ['{{F1}}', '{{F2}}', 'Before relying on an offer, confirm its dates and eligibility.'], sources: %w[F1 F2] }

    expect(tailor.render(plan.to_json, facts)).to be_nil
    expect(tailor.render('{', facts)).to be_nil
  end
end
