# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')
require Rails.root.join('spec/support/plugent_meaning_search')

RSpec.describe Plugent::Assistant::Tools::SearchCatalogue, type: :model do
  include PlugentPublication
  include PlugentMeaningSearch
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { "plugent_catalogue_meaning_role_#{Process.pid}" }
  let(:encoder) { PlugentMeaningSearch::ConceptEncoder.new(/jacket|coat|parka/i => 0, /sandal|footwear/i => 1) }
  let!(:shop) { create(:account, name: 'Meaning Catalogue Shop') }
  let!(:other_shop) { create(:account, name: 'Other Meaning Catalogue Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:other_owner) { create(:user, account: other_shop, role: :administrator) }
  let!(:items) { seed }

  around { |example| with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') { example.run } }

  before do
    create_restricted_role!(connection, role_name)
    publish_fixture(shop, owner)
    publish_fixture(other_shop, other_owner)
    as_role(connection, role_name) do
      [shop, other_shop].each { |account| Plugent::SearchIndex.new(account.id, encoder: encoder).run }
    end
    allow(Plugent::Assistant::TextEncoder).to receive(:new).and_return(encoder)
  end

  after do
    connection.execute('RESET ROLE')
    [[shop, owner], [other_shop, other_owner]].each do |account, actor|
      Plugent::ShopContext.with(account_id: account.id, actor: actor, write: true) do
        [Plugent::CatalogueVariant, Plugent::CatalogueItem].each { |model| model.where(account_id: account.id).delete_all }
      end
    end
    drop_restricted_role!(connection, role_name)
    [owner, other_owner].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    [shop, other_shop].each(&:destroy!)
  end

  def seed
    own = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      {
        jacket: item(shop, 'Quilted Jacket', 'MC-1', 2800, custom_fields: { 'material' => 'Cotton' }),
        voucher: item(shop, 'Gift Voucher', 'COAT-1', 500),
        rain: item(shop, 'Rain Coat', 'MC-2', 1900),
        wool: item(shop, 'Wool Coat', 'MC-3', 4200),
        hidden: item(shop, 'Hidden Parka', 'MC-4', 3500, status: 'hidden')
      }
    end
    own.merge(other: Plugent::ShopContext.with(account_id: other_shop.id, actor: other_owner, write: true) do
      item(other_shop, 'Other Shop Parka', 'OS-1', 3000)
    end)
  end

  def item(account, name, sku, price, **overrides)
    Plugent::CatalogueItem.create!({ account_id: account.id, kind: 'product', name: name, sku: sku, price_mode: 'fixed',
                                     price_bdt: price, stock: 3, status: 'visible' }.merge(overrides))
  end

  def search(query, **arguments)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    as_role(connection, role_name) do
      described_class.new.call(arguments: { 'query' => query }.merge(arguments.transform_keys(&:to_s)), context: context, time_budget: 30.0)
    end
  end

  def ids(result)
    result.dig(:data, :items).pluck(:id)
  end

  it 'returns meaning matches as candidates with current references, inside the shop and its filters' do
    result = search('something warm like a parka')

    expect(ids(result)).to eq(items.values_at(:jacket, :rain, :wool).map(&:id))
    expect(result[:sources].first).to include(id: items[:jacket].id, kind: 'catalogue_item', revision: 1)
    expect(ids(search('something warm like a parka', max_price_bdt: 2000))).to eq([items[:rain].id])
    expect(ids(search('something warm like a parka', kind: 'service'))).to be_empty
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) do
      expect(ids(search('something warm like a parka'))).to be_empty
    end
  end

  it 'keeps an exact SKU match first even when other items match both ways' do
    result = search('COAT-1')

    expect(ids(result)).to eq(items.values_at(:voucher, :rain, :wool, :jacket).map(&:id))
    expect(result[:internal_meta]).to eq(matches: { exact: 1, keyword: 2, spelling: 0, meaning: 1 })
    expect(search('', limit: 2)).not_to have_key(:internal_meta)
  end

  it 'ignores a vector after a published field is withdrawn without a new revision' do
    connection.execute("UPDATE plugent.live_catalogue_items SET custom_fields = '{}' WHERE id = #{items[:jacket].id}")

    expect(ids(search('something warm like a parka'))).to eq(items.values_at(:rain, :wool).map(&:id))
  end
end
