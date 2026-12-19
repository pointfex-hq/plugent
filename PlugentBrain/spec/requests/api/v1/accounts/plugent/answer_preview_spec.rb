# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Plugent answer preview', type: :request do
  self.use_transactional_tests = false

  let!(:shop) { create(:account, name: 'Preview Shop Alpha') }
  let!(:other_shop) { create(:account, name: 'Preview Shop Beta') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:other_owner) { create(:user, account: other_shop, role: :administrator) }
  let!(:staff) { create(:user, account: shop, role: :agent) }

  after do
    [Plugent::KnowledgeGap, Plugent::KnowledgeEntry, Plugent::CatalogueVariant, Plugent::ItemFieldValue, Plugent::CatalogueItem,
     Plugent::BusinessSetting].each { |model| model.where(account_id: [shop.id, other_shop.id]).delete_all }
    AccountUser.where(account_id: [shop.id, other_shop.id]).delete_all
    [owner, other_owner, staff, shop, other_shop].each(&:destroy!)
  end

  def path(account = shop)
    "/api/v1/accounts/#{account.id}/plugent/answer_preview"
  end

  def get_preview(account = shop, actor = owner, params = {})
    get path(account), params: params, headers: actor.create_new_auth_token
    response.parsed_body['data']
  end

  # One sequence checks publication, privacy withdrawal and tenant authorization together.
  # rubocop:disable RSpec/MultipleExpectations
  it 'shows only current published facts and never crosses shops or owner access' do
    visible = Plugent::CatalogueItem.create!(account: shop, name: 'Lamp', sku: 'AB-1', kind: 'product',
                                             status: 'visible', price_mode: 'fixed', price_bdt: 990, stock: 7,
                                             custom_fields: { 'material' => 'Brass', 'internal_cost' => '400' })
    Plugent::CatalogueItem.create!(account: shop, name: 'Secret lamp', kind: 'product', status: 'hidden',
                                   price_mode: 'quote')
    Plugent::CatalogueItem.create!(account: other_shop, name: 'Other lamp', sku: 'AB-1', kind: 'product',
                                   status: 'visible', price_mode: 'fixed', price_bdt: 1250)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Returns', body: 'Bring the receipt.', active: true)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Private number', body: 'Internal 1234.',
                                    active: false, private_entry: true)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Old offer', body: 'Former offer.',
                                    active: true, starts_at: 2.days.ago, expires_at: 1.day.ago, timed_offer: true)
    Plugent::KnowledgeGap.create!(account_id: shop.id, topic: 'warranty')

    result = get_preview
    expect(response).to have_http_status(:ok)
    expect(result.dig('published', 'items').sole).to include('id' => visible.id, 'price_bdt' => '990.00',
                                                             'stock_state' => 'in_stock')
    expect(result.dig('published', 'knowledge').sole['title']).to eq('Returns')
    expect(result.dig('owner', 'hidden_item_count')).to eq(1)
    expect(result.dig('owner', 'unpublished_knowledge_count')).to eq(1)
    expect(result.dig('owner', 'gaps')).to eq(['warranty'])
    expect(result.to_json).not_to include('internal_cost', '400', 'Secret lamp', 'Internal 1234', 'Other lamp', '1250.00', '"stock":7')

    private_variant = Plugent::CatalogueVariant.create!(account: shop, catalogue_item: visible,
                                                        options: { 'private_shape' => 'Internal large' })
    expect(get_preview.dig('published', 'items').sole).to include('price_bdt' => nil, 'stock_state' => 'unknown')
    private_variant.destroy!

    visible.update!(price_bdt: 1010, revision: visible.revision + 1)
    expect(get_preview.dig('published', 'items').sole['price_bdt']).to eq('1010.00')
    visible.update!(status: 'hidden', revision: visible.revision + 1)
    expect(get_preview.dig('published', 'items')).to be_empty

    get_preview(shop, staff)
    expect(response).to have_http_status(:forbidden)
    get_preview(other_shop, owner)
    expect(response).to have_http_status(:not_found)
    expect(get_preview(other_shop, other_owner).dig('published', 'items').sole['price_bdt']).to eq('1250.00')
  end
  # rubocop:enable RSpec/MultipleExpectations

  it 'rejects invalid cursors' do
    get_preview(shop, owner, item_cursor: '-1')
    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'shows only the delivery area whose reviewed fee is missing' do
    setting = Plugent::BusinessSetting.create!(account: shop, delivery_mode: 'zoned', fulfillment_method: 'delivery',
                                               delivery_fee_inside_dhaka_bdt: 0)
    expect(get_preview.dig('owner', 'delivery_fee_gaps')).to eq(['outside_dhaka'])
    setting.update!(fulfillment_method: 'pickup')
    expect(get_preview.dig('owner', 'delivery_fee_gaps')).to be_empty
  end
end
