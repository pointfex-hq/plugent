# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::SearchIndex, type: :model do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { "plugent_search_index_role_#{Process.pid}" }
  let(:dimensions) { Plugent::Assistant::TextEncoder::DIMENSIONS }
  let(:encoder) { fake_encoder }
  let!(:shop) { create(:account, name: 'Index Shop') }
  let!(:other_shop) { create(:account, name: 'Other Index Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:other_owner) { create(:user, account: other_shop, role: :administrator) }
  let!(:records) { seed_shop }

  before do
    create_restricted_role!
    publish_fixture(shop, owner)
    publish_fixture(other_shop, other_owner)
  end

  after do
    connection.execute('RESET ROLE')
    connection.execute("DELETE FROM plugent.search_embeddings WHERE account_id IN (#{shop.id}, #{other_shop.id})")
    [[shop, owner], [other_shop, other_owner]].each do |account, actor|
      Plugent::ShopContext.with(account_id: account.id, actor: actor, write: true) do
        [Plugent::KnowledgeEntry, Plugent::CatalogueVariant, Plugent::CatalogueItem].each { |model| model.where(account_id: account.id).delete_all }
      end
    end
    drop_role!
    [owner, other_owner].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    [shop, other_shop].each(&:destroy!)
  end

  def fake_encoder(failing: false)
    size = dimensions
    Class.new do
      attr_reader :calls

      define_method(:initialize) { @calls = [] }
      define_method(:passages) do |texts|
        raise Plugent::Assistant::TextEncoder::Unavailable if failing

        @calls << texts
        texts.map { |text| Array.new(size, 0.0).tap { |vector| vector[Digest::SHA256.hexdigest(text).to_i(16) % size] = 1.0 } }
      end
    end.new
  end

  def seed_shop
    seed_own_shop.merge(other_policy: seed_other_shop)
  end

  def seed_own_shop
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      jacket = Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Quilted Winter Jacket', sku: 'IDX-1', category: 'Outerwear',
        description: 'Warm padded jacket.', price_mode: 'fixed', price_bdt: 2800, stock: 4, status: 'visible',
        custom_fields: { 'material' => 'Cotton', 'assistant_aliases' => 'coat', 'supplier_cost' => 'SECRET-COST-77' }
      )
      Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item_id: jacket.id, stock: 1,
                                        options: { 'size' => 'XL', 'internal_notes' => 'SECRET-NOTE' })
      {
        jacket: jacket,
        hidden: Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Hidden Velvet Sherwani', sku: 'IDX-2',
                                               price_mode: 'fixed', price_bdt: 9000, stock: 1, status: 'hidden'),
        policy: knowledge(shop, 'Return policy', 'Returns within 7 days.'),
        private_note: knowledge(shop, 'Supplier margin', 'SECRET-MARGIN', private_entry: true),
        inactive: knowledge(shop, 'Old offer', 'Expired text', active: false)
      }
    end
  end

  def seed_other_shop
    Plugent::ShopContext.with(account_id: other_shop.id, actor: other_owner, write: true) do
      knowledge(other_shop, 'Other shop hours', 'Open daily.')
    end
  end

  def knowledge(account, title, body, **overrides)
    Plugent::KnowledgeEntry.create!({ account_id: account.id, kind: 'policy', title: title, body: body, aliases: [],
                                      active: true, private_entry: false }.merge(overrides))
  end

  def create_restricted_role!
    drop_role!
    connection.execute("CREATE ROLE #{role_name} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
    connection.execute("GRANT USAGE ON SCHEMA public TO #{role_name}")
    connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{role_name}")
    File.readlines(Rails.root.join('../ops/local/phase1-runtime.sql')).map(&:strip).select { |line| line.start_with?('GRANT ') }.each do |statement|
      connection.execute(statement.gsub('gate1_runtime', role_name))
    end
  end

  def drop_role!
    return unless connection.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{connection.quote(role_name)}")

    connection.execute("DROP OWNED BY #{role_name}")
    connection.execute("DROP ROLE #{role_name}")
  end

  def index!(account = shop, with: encoder)
    connection.execute("SET ROLE #{role_name}")
    described_class.new(account.id, encoder: with).run
  ensure
    connection.execute('RESET ROLE')
  end

  def stored(account = shop)
    Plugent::SearchEmbedding.where(account_id: account.id).order(:record_kind, :record_id).pluck(:record_kind, :record_id, :record_revision)
  end

  def revise(record, **attributes)
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      record.reload.update!(attributes.merge(revision: record.revision + 1))
    end
    publish_fixture(shop, owner)
  end

  it 'embeds each searchable published record once from public text only, without bumping the shop version' do
    version = -> { Plugent::PublicationVersion.find_by(account_id: shop.id).version }

    expect { expect(index!).to have_attributes(embedded: 2, reused: 0, removed: 0, pending: 0) }.not_to(change(&version))
    expect(stored).to eq([['catalogue_item', records[:jacket].id, 1], ['knowledge_entry', records[:policy].id, 1]])
    texts = encoder.calls.flatten
    expect(texts).to include('Quilted Winter Jacket. Outerwear. Warm padded jacket. material: Cotton. coat. XL')
    expect(texts.join(' ')).not_to match(/SECRET|Sherwani|Supplier margin|Old offer|Other shop/)
    expect(stored(other_shop)).to be_empty
  end

  it 'does nothing on a second run when no published text changed' do
    index!
    calls = encoder.calls.size

    expect(index!).to have_attributes(embedded: 0, reused: 0, removed: 0, pending: 0)
    expect(encoder.calls.size).to eq(calls)
  end

  it 'reuses the vector when only a new revision appears and embeds again when the public text changes' do
    index!
    revise(records[:jacket], price_bdt: 2600)
    expect(index!).to have_attributes(embedded: 0, reused: 1, removed: 1)
    expect(stored).to include(['catalogue_item', records[:jacket].id, 2])

    revise(records[:jacket], description: 'Light rain jacket.')
    expect(index!).to have_attributes(embedded: 1, reused: 0, removed: 1)
    expect(encoder.calls.last.sole).to include('Light rain jacket.')
  end

  it 'removes vectors of hidden records and of other model versions' do
    index!
    connection.execute(<<~SQL.squish)
      INSERT INTO plugent.search_embeddings (account_id, record_kind, record_id, record_revision, model_version, embedding,
        content_digest, created_at, updated_at)
      SELECT account_id, record_kind, record_id, record_revision, 'older-model', embedding, content_digest, now(), now()
      FROM plugent.search_embeddings WHERE account_id = #{shop.id} AND record_kind = 'knowledge_entry'
    SQL
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { records[:jacket].reload.update!(status: 'hidden') }

    expect(index!).to have_attributes(embedded: 0, removed: 2)
    expect(stored).to eq([['knowledge_entry', records[:policy].id, 1]])
  end

  it 'still removes stale vectors and leaves the rest pending while the encoder is down' do
    index!
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { records[:jacket].reload.update!(status: 'hidden') }
    revise(records[:policy], body: 'Returns within 14 days.')

    expect(index!(with: fake_encoder(failing: true))).to have_attributes(embedded: 0, removed: 2, pending: 1)
    expect(stored).to be_empty
  end

  it 'indexes the other shop only in its own context' do
    index!
    expect(index!(other_shop)).to have_attributes(embedded: 1, removed: 0)
    expect(stored(other_shop)).to eq([['knowledge_entry', records[:other_policy].id, 1]])
    expect(stored.size).to eq(2)
  end
end
