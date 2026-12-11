# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PhotoMatches do
  it 'returns no match without a second inference or catalogue lookup when the query has no usable content' do
    encoder = instance_double(Plugent::Assistant::PhotoEncoder)
    budget = instance_double(Plugent::Assistant::ReplyBudget, reserve_photo: nil)
    matcher = described_class.new(account_id: 72, actor: instance_double(User), encoder: encoder, budget: budget)
    expect(encoder).to receive(:query).with('synthetic photo').once.and_return([])
    expect(Plugent::ShopContext).not_to receive(:with)

    result = matcher.call('synthetic photo', language: 'en', text: '')

    expect(result).to include(outcome: 'clarify', reason_code: 'photo_no_match', cards: [], sources: [])
  end
end
