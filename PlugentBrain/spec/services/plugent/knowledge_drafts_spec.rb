# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::KnowledgeDrafts do
  let(:actor) { instance_double(User) }
  let(:provider) { instance_double(Plugent::Assistant::Gemini, configured?: true) }
  let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, reserve: nil) }
  let(:account) { instance_double(Account, id: 1) }
  let(:policy) { instance_double(Plugent::Assistant::PreviewPolicy, eligible?: true, model_enabled?: true) }
  let(:scope) { instance_double(ActiveRecord::Relation) }
  let(:product) { instance_double(Plugent::CatalogueItem, id: 15) }
  let(:service) { described_class.new(account_id: 1, actor: actor, provider: provider, budget: budget) }
  let(:paragraph) do
    'Canvas bag price 800; কম্বল bed offer ঈদের আগে; Exchange: receipt required; Private supplier cost 320'
  end
  let(:proposals) do
    [
      { excerpt: 'Canvas bag price 800', title: 'Canvas bag', scope: 'product', subject: 'Canvas bag', kind: 'other', flags: ['ambiguous_amount'] },
      { excerpt: 'কম্বল bed offer ঈদের আগে', title: 'কম্বল', scope: 'product', subject: 'কম্বল', kind: 'other', flags: ['ambiguous_date'] },
      { excerpt: 'Exchange: receipt required', title: 'Exchange', scope: 'shop', subject: '', kind: 'policy', flags: [] }
    ]
  end

  before do
    allow(Plugent::Assistant::PreviewPolicy).to receive(:load).with(account_id: 1, actor: actor).and_return(policy)
    allow(Plugent::ShopContext).to receive(:with).with(account_id: 1, actor: actor, owner: true).and_yield(account)
    allow(Plugent::CatalogueItem).to receive(:where).with(account_id: 1, status: 'visible').and_return(scope)
    allow(scope).to receive(:where).and_return(scope)
    allow(scope).to receive(:or).and_return(scope)
    allow(scope).to receive(:limit).with(2).and_return(scope)
    allow(scope).to receive(:to_a).and_return([product], [])
  end

  it 'retains excerpts, isolates private lines and separates unresolved drafts without persisting' do
    expect(provider).to receive(:call).once do |facts:, language:, mode:|
      source_match = a_string_including('Canvas bag price 800', 'Exchange: receipt required')
      expect([mode, language, facts.fetch(:text)]).to match([:drafts, 'mixed', source_match])
      expect(facts.fetch(:text)).not_to include('supplier', '320')
      { output: JSON.generate(drafts: proposals) }
    end
    expect(Plugent::KnowledgeEntry).not_to receive(:create!)
    drafts = service.call(paragraph)

    expected_drafts = [
      a_hash_including(active: false, catalogue_item_id: 15, original: 'Canvas bag price 800', review_flags: ['ambiguous_amount']),
      a_hash_including(active: false, timed_offer: true, review_flags: contain_exactly('ambiguous_date', 'ambiguous_product')),
      a_hash_including(active: false, kind: 'policy', body: 'Exchange: receipt required'),
      a_hash_including(active: false, private_entry: true, original: 'Private supplier cost 320')
    ]
    expect(drafts).to match(expected_drafts)
  end

  it 'uses manual fallback when the model invents a number' do
    proposals.first[:excerpt] = 'Canvas bag price 700'
    allow(provider).to receive(:call).and_return(output: JSON.generate(drafts: proposals))

    expect(service.call(paragraph)).to be_nil
  end

  it 'uses manual fallback when settings disable the model or it times out' do
    allow(policy).to receive(:model_enabled?).and_return(false)
    expect(service.call(paragraph)).to be_nil

    allow(policy).to receive(:model_enabled?).and_return(true)
    allow(provider).to receive(:call).and_raise(Plugent::Assistant::Gemini::Error, 'provider_timeout')
    expect(service.call(paragraph)).to be_nil
  end
end
