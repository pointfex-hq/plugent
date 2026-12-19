# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Catalogue shop fields', type: :request do
  self.use_transactional_tests = false
  let!(:shop) { create(:account) }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:staff) { create(:user, account: shop, role: :agent) }
  let(:base) { { name: 'Reed', kind: 'service', price_mode: 'fixed', price_bdt: '20' } }
  let(:path) { "/api/v1/accounts/#{shop.id}/plugent/catalogue" }

  after do
    [Plugent::ShopField, Plugent::CatalogueVariant, Plugent::CatalogueItem].each { |model| model.where(account_id: shop.id).delete_all }
    AccountUser.where(account_id: shop.id).delete_all
    [owner, staff, shop].each(&:destroy!)
  end

  def send_to(method, suffix, body, actor = owner)
    public_send(method, path + suffix, params: body, as: :json, headers: actor.create_new_auth_token)
    response.parsed_body['data']
  end

  def field(type, label, kind = 'attribute')
    record = Plugent::ShopFieldRegistry.define!(shop, type: type, label: label, meaning: label, kind: kind)
    record.update!(publication: 'published')
    record
  end

  it 'defaults to hidden, requires zero confirmation and guards published edits' do
    send_to(:post, '', base.merge(price_bdt: '0'))
    expect(response).to have_http_status(422)
    item = send_to(:post, '', base.merge(price_bdt: '0', confirm_zero: true))
    expect(item).to include('status' => 'hidden', 'stock' => nil)
    url = "/#{item['id']}"
    send_to(:patch, url, { revision: 1, status: 'visible' })
    expect(response).to have_http_status(422)
    send_to(:patch, url, { revision: 1, status: 'visible', publish: true })
    expect(response).to have_http_status(:ok)
    send_to(:patch, url, { revision: 2, name: 'Different' })
    expect(response).to have_http_status(422)
  end

  it 'preserves typed data, rejects stale edits and keeps internal values private' do
    weight = field('decimal', 'Weight')
    insured = field('boolean', 'Insured')
    values = { 'shade' => '005', 'warranty_months' => '12', weight.storage_key => '0.75', insured.storage_key => false, 'cost' => '888' }
    revisions = { weight.storage_key => weight.revision, insured.storage_key => insured.revision }
    item = send_to(:post, '', base.merge(custom_fields: values, field_revisions: revisions))
    url = "/#{item.fetch('id')}"
    result = send_to(:patch, url, { name: 'Edited', revision: 1 })
    expect(result['custom_fields']).to eq(values.merge('warranty_months' => 12))
    send_to(:patch, url, { name: 'Old', revision: 1 })
    expect(response).to have_http_status(:conflict)
    send_to(:get, url, {}, staff)
    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body.dig('error', 'code')).to eq('owner_required')
    send_to(:get, '', {}, staff)
    expect(response).to have_http_status(:forbidden)
    send_to(:patch, url, { revision: 2, custom_fields: { weight.storage_key => '2 kg' }, field_revisions: revisions })
    expect(response).to have_http_status(422)
    expect(Plugent::CatalogueItem.find(item['id']).custom_fields[weight.storage_key]).to eq('0.75')
  end

  it 'creates a real option pair, refuses stale field definitions and blocks archived edits' do
    axis = field('text', 'Tension', 'axis')
    item = send_to(:post, '', base)
    url = "/#{item.fetch('id')}"
    body = { options: { axis.storage_key => 'Tight', 'size' => 'S' }, price_bdt: '23', field_revisions: { axis.storage_key => 1 } }
    send_to(:post, "#{url}/variants", body)
    expect(response).to have_http_status(:conflict)
    body[:field_revisions][axis.storage_key] = axis.revision
    expect(send_to(:post, "#{url}/variants", body)).to include('price_bdt' => '23.00', 'stock' => nil)
    send_to(:delete, url, { revision: 1 })
    send_to(:patch, url, { revision: 2, name: 'Archived' })
    expect(response).to have_http_status(:not_found)
  end

  it 'keeps display order separate from uniqueness and enforces option limits' do
    item = send_to(:post, '', base)
    url = "/#{item.fetch('id')}/variants"
    options = { 'material' => 'Copper', 'size' => 'L' }
    row = send_to(:post, url, { options: options })
    expect(row.fetch('options').keys).to eq(options.keys)
    send_to(:post, url, { options: options.to_a.reverse.to_h })
    expect(response).to have_http_status(:conflict)
    send_to(:post, url, { options: 7.times.to_h { |n| ["x#{n}", 'a'] } })
    expect(response).to have_http_status(422)
    expect(Plugent::CatalogueVariant.where(account_id: shop.id).count).to eq(1)
  end

  it 'rejects leaked contacts and credentials and keeps blank and zero warranty separate' do
    send_to(:post, '', base.merge(description: 'private@example.invalid'))
    expect(response).to have_http_status(422)
    send_to(:post, '', base.merge(custom_fields: { 'material' => 'password: example' }))
    expect(response).to have_http_status(422)
    item = send_to(:post, '', base.merge(custom_fields: { 'warranty_months' => '' }))
    expect(item['custom_fields']).to eq('warranty_months' => '')
    result = send_to(:patch, "/#{item.fetch('id')}", { revision: 1, custom_fields: { 'warranty_months' => 0 } })
    expect(result['custom_fields']).to eq('warranty_months' => 0)
  end
end
