# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::KnowledgeDrafts do
  let(:actor) { instance_double(User) }
  let(:account) { instance_double(Account, id: 1) }
  let(:scope) { instance_double(ActiveRecord::Relation) }
  let(:service) { described_class.new(account_id: 1, actor: actor) }
  let(:paragraph) { 'Canvas bag price 800; কম্বল bed offer ঈদের আগে; Exchange: receipt required; Kena dam 320' }

  before do
    allow(Plugent::ShopContext).to receive(:with).with(account_id: 1, actor: actor, owner: true).and_yield(account)
    allow(Plugent::CatalogueItem).to receive(:visible_to_assistant).with(1).and_return(scope)
  end

  it 'never invokes a provider or charges buyer budget for an owner draft' do
    expect(Plugent::Assistant::ProviderRouter).not_to receive(:configured)
    expect(Plugent::Assistant::ReplyBudget).not_to receive(:new)
    result = service.call(paragraph)
    expect(result.manual_fallback).to be(true)
    expect(result.drafts.pluck(:original)).to eq(paragraph.split('; '))
    expect(result.drafts.last).to include(private_entry: true, active: false)
    expect(result.drafts.second[:review_flags]).to include('ambiguous_date')
  end

  it 'preserves manual mode without any attempts to draft remotely' do
    expect(Plugent::Assistant::ProviderRouter).not_to receive(:configured)
    expect(service.call(paragraph, manual: true).drafts.size).to eq(4)
  end
end
