# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Knowledge applicability', type: :model do
  let(:shop) { create(:account) }
  let(:item) { Plugent::CatalogueItem.create!(account: shop, name: 'Sail', status: 'visible', kind: 'product', price_mode: 'quote') }
  let(:variant) { Plugent::CatalogueVariant.create!(account: shop, catalogue_item: item, options: { 'size' => 'L' }) }
  let(:facts) { { account: shop, title: 'Repair', body: 'Bring fabric.', kind: 'policy', active: true } }

  def answers
    Plugent::KnowledgeEntry.eligible_for_assistant(shop.id)
  end

  it 'checks both boundaries without writes and does not allow permanent scheduled offers' do
    entry = Plugent::KnowledgeEntry.create!(facts.merge(starts_at: 1.hour.from_now, expires_at: 2.hours.from_now))
    expect(answers).to be_empty
    travel 90.minutes do
      expect(answers).to include(entry)
    end
    travel 3.hours do
      expect(answers).to be_empty
    end
    expect(entry.update(timed_offer: true, expires_at: nil)).to be(false)
  end

  it 'requires the exact selected variant and never broadens after removal' do
    entry = Plugent::KnowledgeEntry.create!(facts.merge(catalogue_item: item, variant_id: variant.id, variant_revision: variant.revision))
    expect(answers).to be_empty
    expect(Plugent::KnowledgeScope.for_variant(shop.id, variant.id)).to include(entry)
    id = variant.id
    variant.destroy!
    expect(entry.reload).to have_attributes(active: false, lost_variant: true, body: 'Bring fabric.')
    expect(entry.update(active: true)).to be(false)
    expect(Plugent::KnowledgeScope.for_variant(shop.id, id)).to be_empty
    expect(answers).to be_empty
  end

  it 'rejects a cross-tenant variant even when model validation is bypassed' do
    other = create(:account)
    foreign = Plugent::CatalogueItem.create!(account: other, name: 'Board', kind: 'product', price_mode: 'quote')
    option = Plugent::CatalogueVariant.create!(account: other, catalogue_item: foreign, options: { 'size' => 'L' })
    entry = Plugent::KnowledgeEntry.create!(facts.merge(catalogue_item: item))
    expect do
      entry.update_columns(variant_id: option.id, variant_revision: option.revision) # rubocop:disable Rails/SkipsModelValidations
    end.to raise_error(ActiveRecord::InvalidForeignKey)
  end

  it 'keeps a custom topic tied to its reviewed definition' do
    topic = Plugent::ShopFieldRegistry.define!(shop, label: 'Reefing', meaning: 'Shortening sails', type: 'text', kind: 'topic')
    topic.update!(publication: 'published')
    entry = Plugent::KnowledgeEntry.create!(facts.merge(topic_id: topic.id, topic_revision: topic.revision))
    expect(answers).to include(entry)
    topic.update!(publication: 'private')
    expect(answers).to be_empty
  end

  it 'distinguishes missing, covered zero, uncovered zone and unsupported method' do
    setting = Plugent::BusinessSetting.new(account: shop)
    expect(setting.delivery_configured?).to be(false)
    setting.update!(delivery_mode: 'zoned', delivery_fee_inside_dhaka_bdt: 0)
    expect(setting.rate_for('inside_dhaka', 'delivery')).to eq(0)
    expect(setting.rate_for('outside_dhaka', 'delivery')).to be_nil
    expect(setting.rate_for('inside_dhaka', 'pickup')).to be_nil
  end
end
