# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Plugent meaning-search indexing after Owner changes', type: :request do
  self.use_transactional_tests = false
  let!(:shop) { create(:account) }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:staff) { create(:user, account: shop, role: :agent) }
  let(:path) { "/api/v1/accounts/#{shop.id}/plugent/catalogue" }
  let(:item) { { name: 'Reed Mat', kind: 'product', price_mode: 'fixed', price_bdt: '450' } }

  around do |example|
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') { example.run }
  end

  after do
    Redis::Alfred.delete("plugent:search_index:#{shop.id}")
    [Plugent::CatalogueVariant, Plugent::CatalogueItem].each { |model| model.where(account_id: shop.id).delete_all }
    AccountUser.where(account_id: shop.id).delete_all
    [owner, staff, shop].each(&:destroy!)
  end

  def save(body, actor = owner)
    post path, params: body, as: :json, headers: actor.create_new_auth_token
  end

  it 'queues the shop after a successful Owner save and never after a rejected or non-owner request' do
    expect { save(item.merge(price_bdt: '-5')) }.not_to have_enqueued_job(Plugent::IndexSearchEmbeddingsJob)
    expect(response).to have_http_status(:unprocessable_entity)

    expect { save(item, staff) }.not_to have_enqueued_job(Plugent::IndexSearchEmbeddingsJob)
    expect(response).to have_http_status(:forbidden)

    expect { save(item) }.to have_enqueued_job(Plugent::IndexSearchEmbeddingsJob).with(shop.id)
    expect(response).to have_http_status(:created)
  end

  it 'queues nothing while the encoder is off' do
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) do
      expect { save(item) }.not_to have_enqueued_job(Plugent::IndexSearchEmbeddingsJob)
    end
  end
end
