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
  let(:paragraph) { 'Canvas bag price 800; কম্বল bed offer ঈদের আগে; Exchange: receipt required; Kena dam 320' }
  let(:proposals) do
    [
      entry(1, 'Canvas bag price 800', 'Canvas bag', scope: 'product', subject: 'Canvas bag'),
      entry(2, 'কম্বল bed offer ঈদের আগে', 'কম্বল', scope: 'product', subject: 'কম্বল'),
      entry(3, 'Exchange: receipt required', 'Exchange', kind: 'policy')
    ]
  end

  before do
    allow(Plugent::Assistant::PreviewPolicy).to receive(:load).with(account_id: 1, actor: actor).and_return(policy)
    allow(Plugent::ShopContext).to receive(:with).with(account_id: 1, actor: actor, owner: true).and_yield(account)
    allow(Plugent::CatalogueItem).to receive(:where).with(account_id: 1, status: 'visible').and_return(scope)
    allow(scope).to receive_messages(where: scope, or: scope)
    allow(scope).to receive(:limit).with(2).and_return(scope)
    allow(scope).to receive(:to_a).and_return([product], [])
  end

  def entry(id, excerpt, title, scope: 'shop', subject: '', kind: 'other')
    { item_id: id, excerpt: excerpt, title: title, scope: scope, subject: subject, kind: kind, flags: [], confidence: 'high',
      private_entry: false, numbers: Plugent::KnowledgeText.numbers(excerpt), dates: Plugent::KnowledgeText.dates(excerpt) }
  end

  it 'sends only screened items and preserves their order and exact excerpts' do
    expect(provider).to receive(:call).once do |facts:, language:, mode:|
      expect([mode, language]).to eq([:drafts, 'mixed'])
      expect(facts.fetch(:items).pluck(:item_id)).to eq([1, 2, 3])
      expect(facts.fetch(:items).pluck(:text)).to eq(proposals.pluck(:excerpt))
      { output: JSON.generate(drafts: proposals.reverse) }
    end
    expect(Plugent::KnowledgeEntry).not_to receive(:create!)
    result = service.call(paragraph)

    expect(result.manual_fallback).to be(false)
    expect(result.drafts).to match([
                                     a_hash_including(active: false, catalogue_item_id: 15, review_flags: ['ambiguous_amount']),
                                     a_hash_including(active: false, timed_offer: true,
                                                      review_flags: contain_exactly('ambiguous_date', 'ambiguous_product')),
                                     a_hash_including(active: false, kind: 'policy', body: 'Exchange: receipt required'),
                                     a_hash_including(active: false, private_entry: true, original: 'Kena dam 320')
                                   ])
  end

  it 'retries once when structurally valid model rows merge or invent facts' do
    invalid = proposals.first.merge(excerpt: "#{proposals.first[:excerpt]} #{proposals.second[:excerpt]}", numbers: ['700'])
    expect(provider).to receive(:call).twice.and_return({ output: JSON.generate(drafts: [invalid]) }, { output: JSON.generate(drafts: proposals) })

    expect(service.call(paragraph).manual_fallback).to be(false)
  end

  it 'keeps separate deterministic drafts when both validation attempts fail' do
    expect(provider).to receive(:call).twice.and_return(output: '{')
    result = service.call(paragraph)

    expect(result.manual_fallback).to be(true)
    expect(result.drafts.pluck(:original)).to eq(proposals.pluck(:excerpt) + ['Kena dam 320'])
  end

  it 'does not call a model in manual mode or retry a provider timeout' do
    expect(provider).to receive(:call).once.and_raise(Plugent::Assistant::ProviderAdapter::Error, 'provider_timeout')
    expect(service.call(paragraph, manual: true).drafts.size).to eq(4)
    expect(service.call(paragraph).manual_fallback).to be(true)
  end
end
