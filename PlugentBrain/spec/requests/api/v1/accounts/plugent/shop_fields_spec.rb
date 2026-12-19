# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Shop vocabulary and setup', type: :request do
  self.use_transactional_tests = false

  let!(:shop) { create(:account) }
  let!(:other) { create(:account) }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:staff) { create(:user, account: shop, role: :agent) }
  let(:definition) { { label: 'Stitch', meaning: 'Thread pattern', type: 'text' } }

  after do
    [Plugent::ShopField, Plugent::SetupProfile, Plugent::BusinessSetting, Plugent::KnowledgeEntry, Plugent::CatalogueItem].each do |model|
      model.where(account_id: shop.id).delete_all
    end
    AccountUser.where(account_id: shop.id).delete_all
    [owner, staff, shop, other].each(&:destroy!)
  end

  def send_request(method, path, body = {}, user: owner, account: shop)
    public_send(method, "/api/v1/accounts/#{account.id}/plugent/#{path}", params: body, headers: user.create_new_auth_token, as: :json)
    response.parsed_body['data']
  end

  it 'starts without a template and saves language without authorizing free delivery' do
    profile = send_request(:patch, 'setup', { template_key: 'blank', step: 2, revision: 0 })
    expect(profile).to include('template_key' => 'blank')
    expect(send_request(:get, 'settings')['tone']).to eq('professional')
    expect(send_request(:patch, 'settings', { revision: 0, language: 'bn' })['delivery_fee_bdt']).to be_nil
    setting = Plugent::BusinessSetting.find_by!(account_id: shop.id)
    expect(Plugent::Assistant::Tools::GetDeliveryFee.new.read_setting(setting, nil).dig(:data, :configured)).to be(false)
    expect(send_request(:patch, 'settings', { revision: 1, delivery_fee_bdt: '0' })['delivery_fee_bdt']).to eq('0.00')
  end

  it 'requires owner membership and rejects an edit from a stale tab' do
    field = send_request(:post, 'shop_fields', { definition: definition })
    expect(field).to include('publication' => 'draft')
    path = "shop_fields/#{field['id']}"
    expect(send_request(:patch, path, { revision: 1, publication: 'published' })['publication']).to eq('published')
    send_request(:patch, path, { revision: 1, publication: 'private' })
    expect(response).to have_http_status(:conflict)
    send_request(:patch, path, { revision: 2, publication: 'retired' }, user: staff)
    expect(response).to have_http_status(:forbidden)
    send_request(:get, 'shop_fields', {}, account: other)
    expect(response).to have_http_status(:not_found)
  end

  it 'counts eligible hours independently of catalogue or private notes' do
    send_request(:patch, 'setup', { template_key: 'blank', step: 2, revision: 0 })
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'hours', title: 'Hours', body: 'Monday', active: true, private_entry: true)
    expect(send_request(:get, 'setup').dig('readiness', 'knowledge')).to be(false)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'hours', title: 'Desk', body: 'Friday', active: true)
    send_request(:patch, 'setup', { step: 3, revision: 1 })
    expect(send_request(:patch, 'setup', { step: 4, completed: true, revision: 2 })).to include('completed' => true)
  end

  it 'offers a blank CSV before setup and preserves legacy tone defaults' do
    get "/api/v1/accounts/#{shop.id}/plugent/catalogue/import/template", headers: owner.create_new_auth_token
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('name')
    send_request(:patch, 'setup', { template_key: 'fashion', step: 2, revision: 0 })
    expect(send_request(:get, 'settings')['tone']).to eq('friendly')
  end

  it 'allows service-only, mixed and catalogue-only shops to progress independently' do
    send_request(:patch, 'setup', { template_key: 'blank', step: 2, revision: 0 })
    expect(send_request(:get, 'setup')['readiness']).to include('knowledge' => false, 'catalogue' => false)
    service = Plugent::CatalogueItem.create!(account: shop, kind: 'service', name: 'Tuning', price_mode: 'quote')
    expect(send_request(:get, 'setup')['readiness']).to include('knowledge' => false, 'catalogue' => true)
    Plugent::CatalogueItem.create!(account: shop, kind: 'product', name: 'Peg', price_mode: 'quote')
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'faq', title: 'Tools', body: 'Included', active: true)
    expect(send_request(:get, 'setup')['readiness']).to include('knowledge' => true, 'catalogue' => true)
    service.update!(status: 'hidden')
    expect(send_request(:get, 'setup').dig('readiness', 'catalogue')).to be(true)
  end
end
