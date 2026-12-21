# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::Assistant::Tools::SearchShopKnowledge, type: :model do
  include PlugentPublication
  self.use_transactional_tests = false

  # Maps text to one of a few fixed directions, so a query and a passage about the same concept are identical.
  concept_encoder = Class.new do
    def vector(text)
      concepts = { /return|send it back|ferot/i => 0, /showroom|hours|open/i => 1 }
      index = concepts.find { |pattern, _index| text.match?(pattern) }&.last || 2
      Array.new(Plugent::Assistant::TextEncoder::DIMENSIONS, 0.0).tap { |values| values[index] = 1.0 }
    end

    def passages(texts, **) = texts.map { |text| vector(text) }
    def query(text, **) = vector(text)
  end

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { "plugent_meaning_search_role_#{Process.pid}" }
  let(:encoder) { concept_encoder.new }
  let!(:shop) { create(:account, name: 'Meaning Shop') }
  let!(:other_shop) { create(:account, name: 'Other Meaning Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:other_owner) { create(:user, account: other_shop, role: :administrator) }
  let!(:entries) { seed }

  around { |example| with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') { example.run } }

  before do
    create_restricted_role!
    publish_fixture(shop, owner)
    publish_fixture(other_shop, other_owner)
    as_runtime do
      [shop, other_shop].each { |account| Plugent::SearchIndex.new(account.id, encoder: encoder).run }
    end
    allow(Plugent::Assistant::TextEncoder).to receive(:new).and_return(encoder)
  end

  after do
    connection.execute('RESET ROLE')
    [[shop, owner], [other_shop, other_owner]].each do |account, actor|
      Plugent::ShopContext.with(account_id: account.id, actor: actor, write: true) do
        [Plugent::KnowledgeEntry, Plugent::CatalogueItem].each { |model| model.where(account_id: account.id).delete_all }
      end
    end
    drop_role!
    [owner, other_owner].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    [shop, other_shop].each(&:destroy!)
  end

  def seed
    own = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      shoe = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Leather Sandal', sku: 'MS-1',
                                            price_mode: 'fixed', price_bdt: 900, stock: 2, status: 'visible')
      {
        policy: knowledge(shop, 'Return policy', 'Returns within 7 days with the receipt.'),
        hours: knowledge(shop, 'Showroom hours', 'Open 10am to 8pm daily.'),
        private_returns: knowledge(shop, 'Return margin notes', 'Internal return costs.', private_entry: true),
        sandal_returns: knowledge(shop, 'Sandal return rule', 'Sandals return unworn only.', catalogue_item_id: shoe.id)
      }
    end
    own.merge(other: Plugent::ShopContext.with(account_id: other_shop.id, actor: other_owner, write: true) do
      knowledge(other_shop, 'Other return policy', 'Returns within 3 days.')
    end)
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

  def as_runtime
    connection.execute("SET ROLE #{role_name}")
    yield
  ensure
    connection.execute('RESET ROLE')
  end

  def search(query, **arguments)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    as_runtime do
      described_class.new.call(arguments: { 'query' => query }.merge(arguments.transform_keys(&:to_s)), context: context, time_budget: 30.0)
    end
  end

  def ids(result)
    result.dig(:data, :entries).pluck(:id)
  end

  it 'finds a policy by meaning when no keyword matches, with a current reference and only inside the shop scope' do
    result = search('can I send it back?')

    expect(ids(result)).to eq([entries[:policy].id])
    expect(result[:sources]).to eq([{ id: entries[:policy].id, kind: 'faq', label: 'Return policy', revision: 1, fields_used: %w[title body] }])
    item_scoped = search('can I send it back?', item_id: Plugent::CatalogueItem.find_by(sku: 'MS-1').id)
    expect(ids(item_scoped)).to contain_exactly(entries[:policy].id, entries[:sandal_returns].id)
  end

  it 'returns nothing by meaning below the floor or while the encoder is off' do
    expect(ids(search('do you sell laptops'))).to be_empty
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) do
      expect(ids(search('can I send it back?'))).to be_empty
    end
  end

  it 'keeps the keyword match when the encoder fails' do
    allow(encoder).to receive(:query).and_raise(Plugent::Assistant::TextEncoder::Unavailable)

    expect(ids(search('showroom hours'))).to eq([entries[:hours].id])
  end

  it 'ignores a vector whose record changed since it was indexed' do
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      entries[:policy].reload.update!(body: 'Exchanges only, no refunds.', revision: 2)
    end
    publish_fixture(shop, owner)
    expect(ids(search('can I send it back?'))).to be_empty

    connection.execute(<<~SQL.squish)
      UPDATE plugent.search_embeddings SET record_revision = 2
      WHERE account_id = #{shop.id} AND record_kind = 'knowledge_entry' AND record_id = #{entries[:policy].id}
    SQL
    expect(ids(search('can I send it back?'))).to be_empty
  end
end
