# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::Assistant::PhotoMatches do
  include PlugentPublication
  it 'returns no match without a second inference or catalogue lookup when the query has no usable content' do
    encoder = instance_double(Plugent::Assistant::PhotoEncoder)
    budget = instance_double(Plugent::Assistant::ReplyBudget, reserve_photo: nil)
    matcher = described_class.new(account_id: 72, actor: instance_double(User), encoder: encoder, budget: budget)
    expect(encoder).to receive(:query).with('synthetic photo').once.and_return([])
    expect(Plugent::ShopContext).not_to receive(:with)

    result = matcher.call('synthetic photo', language: 'en', text: '')

    expect(result).to include(outcome: 'clarify', reason_code: 'photo_no_match', cards: [], sources: [])
  end

  describe 'caption-free visual confirmation' do
    self.use_transactional_tests = false

    let(:shop) { create(:account) }
    let(:owner) { create(:user, account: shop, role: :administrator) }
    let(:vector) { [1.0] + Array.new(511, 0.0) }
    let(:encoder) { instance_double(Plugent::Assistant::PhotoEncoder, query: [vector, vector]) }
    let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, reserve_photo: nil) }
    let(:matcher) { described_class.new(account_id: shop.id, actor: owner, encoder: encoder, budget: budget) }

    def photo(rgb)
      (Vips::Image.black(96, 96) + rgb).cast(:uchar).write_to_buffer('.webp')
    end

    before do
      Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
        item = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Blue shirt', sku: 'SHIRT-01',
                                              price_mode: 'fixed', price_bdt: 100, stock: 2, status: 'visible')
        bytes = photo([25, 70, 180])
        Plugent::CatalogueImage.create!(account_id: shop.id, catalogue_item_id: item.id, bytes: bytes, byte_count: bytes.size,
                                        photo_embedding: vector, photo_embedding_version: Plugent::Assistant::PhotoEncoder::VERSION,
                                        photo_embedding_digest: Digest::SHA256.hexdigest(bytes))
      end
      publish_fixture(shop, owner)
    end

    after do
      Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
        Plugent::CatalogueImage.where(account_id: shop.id).delete_all
        Plugent::CatalogueItem.where(account_id: shop.id).delete_all
      end
      owner.account_users.delete_all
      owner.destroy!
      shop.destroy!
    end

    it 'removes an inconsistent visual hit and its source without retrying the rejected result' do
      result = matcher.call(photo([50, 165, 30]), language: 'en', text: '')
      expect(result).to include(reason_code: 'photo_no_match', cards: [], sources: [])
      expect(encoder).to have_received(:query).once
    end

    it 'returns a single card and source for repeated matching views' do
      result = matcher.call(photo([20, 65, 185]), language: 'en', text: '')
      expect(result[:cards].pluck(:sku)).to eq(['SHIRT-01'])
      expect(result[:sources]).to eq(result[:cards].pluck(:source))
      expect(matcher.refresh(result)[:cards]).to eq(result[:cards])
    end
  end
end
