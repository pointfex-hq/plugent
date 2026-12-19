# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::AssistantContext, type: :model do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { 'plugent_p21_assistant_rls_test_role' }
  let(:runtime_sql_path) { Rails.root.join('../ops/local/phase1-runtime.sql') }

  let!(:shop_a) { create(:account, name: 'Shop Alpha') }
  let!(:shop_b) { create(:account, name: 'Shop Beta') }
  let!(:owner_a) { create(:user, account: shop_a, role: :administrator) }
  let!(:owner_b) { create(:user, account: shop_b, role: :administrator) }
  let!(:agent_a) { create(:user, account: shop_a, role: :agent) }

  let!(:seeded) { seed_shop_a!.merge(seed_shop_b!) }

  before do
    create_restricted_role!
    publish_fixture(shop_a, owner_a)
    publish_fixture(shop_b, owner_b)
  end

  after do
    connection.execute('RESET ROLE')
    cleanup_seeded_records!
    connection.execute("DROP OWNED BY #{role_name}") if role_exists?(role_name)
    connection.execute("DROP ROLE IF EXISTS #{role_name}")
  end

  def role_exists?(name)
    connection.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{connection.quote(name)}").present?
  end

  def create_restricted_role!
    reset_role!
    grant_public_schema!
    apply_plugent_grants!
  end

  def reset_role!
    connection.execute("DROP OWNED BY #{role_name}") if role_exists?(role_name)
    connection.execute("DROP ROLE IF EXISTS #{role_name}")
    connection.execute("CREATE ROLE #{role_name} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
  end

  def grant_public_schema!
    connection.execute("GRANT USAGE, CREATE ON SCHEMA public TO #{role_name}")
    connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{role_name}")
    connection.execute("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO #{role_name}")
  end

  def apply_plugent_grants!
    File.readlines(runtime_sql_path).map(&:strip).select { |line| line.start_with?('GRANT ') }.each do |statement|
      connection.execute(statement.gsub('gate1_runtime', role_name))
    end
  end

  def seed_shop_a!
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      seed_shop_a_catalogue.merge(seed_shop_a_knowledge_and_settings)
    end
  end

  def seed_shop_a_catalogue
    visible = create_item(shop_a, name: 'Alpha Cotton Panjabi', sku: 'ALP-1', status: 'visible')
    hidden = create_item(shop_a, name: 'Alpha Hidden Item', sku: 'ALP-2', status: 'hidden')
    archived = create_item(shop_a, name: 'Alpha Archived Item', sku: 'ALP-3', status: 'archived')
    {
      visible_a: visible, hidden_a: hidden, archived_a: archived,
      variant_visible_a: create_variant(shop_a, visible, 'black-l'),
      variant_hidden_a: create_variant(shop_a, hidden, 'red-m')
    }
  end

  def seed_shop_a_knowledge_and_settings
    {
      public_kb_a: create_knowledge(shop_a, title: 'Return Policy'),
      private_kb_a: create_knowledge(shop_a, title: 'Supplier Cost', private_entry: true),
      inactive_kb_a: create_knowledge(shop_a, title: 'Draft Policy', active: false),
      expired_kb_a: create_knowledge(shop_a, title: 'Expired Offer', timed_offer: true, expires_at: 1.day.ago),
      setting_a: Plugent::BusinessSetting.create!(account_id: shop_a.id, language: 'bn', tone: 'friendly', delivery_fee_bdt: 60),
      profile_a: Plugent::SetupProfile.create!(account_id: shop_a.id, template_key: 'fashion'),
      import_a: Plugent::ImportPreview.create!(
        account_id: shop_a.id, initiator_id: owner_a.id, template_key: 'fashion', template_version: 1,
        file_digest: 'b' * 64, expires_at: 1.hour.from_now
      )
    }
  end

  def seed_shop_b!
    Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) do
      visible = create_item(shop_b, name: 'Beta Silk Panjabi', sku: 'BET-1', status: 'visible')
      {
        visible_b: visible,
        variant_visible_b: create_variant(shop_b, visible, 'white-xl'),
        public_kb_b: create_knowledge(shop_b, title: 'Beta Delivery Policy'),
        setting_b: Plugent::BusinessSetting.create!(account_id: shop_b.id, language: 'en', tone: 'professional', delivery_fee_bdt: 120)
      }
    end
  end

  def create_item(account, name:, sku:, status:)
    Plugent::CatalogueItem.create!(
      account_id: account.id, kind: 'product', name: name, sku: sku,
      price_mode: 'fixed', price_bdt: 1500, stock: 5, status: status
    )
  end

  def create_variant(account, item, signature)
    Plugent::CatalogueVariant.create!(
      account_id: account.id, catalogue_item_id: item.id, options: { 'size' => signature },
      option_signature: signature, price_bdt: 1550, stock: 2
    )
  end

  def create_knowledge(account, attrs)
    defaults = { kind: 'policy', body: "#{attrs.fetch(:title)} details", active: true, private_entry: false }
    Plugent::KnowledgeEntry.create!(defaults.merge(attrs).merge(account_id: account.id))
  end

  def cleanup_seeded_records!
    [[shop_a, owner_a], [shop_b, owner_b]].each { |account, owner| cleanup_shop!(account, owner) }
    [owner_a, owner_b, agent_a].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    shop_a.destroy!
    shop_b.destroy!
  end

  def cleanup_shop!(account, owner)
    account.update!(custom_attributes: {})
    Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
      [Plugent::ShopField, Plugent::ImportPreview, Plugent::CatalogueVariant, Plugent::CatalogueItem,
       Plugent::KnowledgeEntry, Plugent::BusinessSetting, Plugent::SetupProfile].each do |model|
        model.where(account_id: account.id).delete_all
      end
    end
  end

  def as_restricted_role
    connection.execute("SET ROLE #{role_name}")
    flags = connection.select_rows('SELECT current_user, rolsuper, rolbypassrls FROM pg_roles WHERE rolname = current_user').first
    expect(flags).to eq([role_name, false, false])
    yield
  ensure
    connection.execute('RESET ROLE')
  end

  it 'isolates owner values, aliases and complete variant identities from staff and the assistant' do
    as_restricted_role do
      key = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do |account|
        field = Plugent::ShopFieldRegistry.define!(account, label: 'Width', meaning: 'Trim width', aliases: ['Loomspan'], type: 'decimal', unit: 'cm')
        field.update!(publication: 'published')
        Plugent::ShopFieldRegistry.define!(account, label: 'Cost', meaning: 'Internal', type: 'integer')
        seeded[:visible_a].update!(custom_fields: { field.storage_key => '2.50', 'supplier' => 'Loomspan secret' })
        expect(seeded[:visible_a].owner_fields['supplier']).to eq('Loomspan secret')
        field.storage_key
      end
      expect { Plugent::ShopContext.with(account_id: shop_a.id, actor: agent_a) { true } }
        .to raise_error(Plugent::ShopContext::WriteDenied)
      Account.transaction do
        connection.execute("SET LOCAL plugent.account_id = '#{shop_a.id}'")
        connection.execute("SET LOCAL plugent.actor_id = '#{agent_a.id}'")
        expect([Plugent::ItemFieldValue.count, Plugent::VariantIdentity.count]).to eq([0, 0])
        expect(Plugent::ShopField.count).to eq(0)
        expect(Plugent::CatalogueItem.count).to eq(0)
        expect(Plugent::CatalogueVariant.count).to eq(0)
        expect(Plugent::CatalogueImage.count).to eq(0)
      end
      connection.execute('RESET ROLE')
      publish_fixture(shop_a, owner_a)
      connection.execute("SET ROLE #{role_name}")
      described_class.for_owner_preview(account_id: shop_a.id, actor: owner_a).with_read_access do
        expect(Plugent::ShopField.count).to eq(0)
        expect(Plugent::Facts.source::ShopField.pluck(:storage_key)).to eq([key])
        expect([Plugent::ItemFieldValue.count, Plugent::VariantIdentity.count]).to eq([0, 0])
        expect(Plugent::Facts.source::CatalogueItem.find(seeded[:visible_a].id).custom_fields).to eq(key => '2.5')
        true
      end
      context = described_class.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      redis = Redis.new(url: ENV.fetch('REDIS_URL'), password: ENV['REDIS_PASSWORD'])
      cached = "b09:#{SecureRandom.uuid}"
      version = context.with_read_access do |account|
        expect(Plugent::Facts.source::ShopField.sole.names).to include('loomspan')
        Plugent::PublicationVersion.find_by!(account_id: account.id).version
      end
      redis.setex(cached, 60, JSON.generate([{ kind: 'publication_version', version: version }]))
      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        Plugent::ShopField.find_by!(storage_key: key).update!(publication: 'private')
        page = Plugent::PublicationChange.new(shop_a, owner_a).review
        expect(page.to_json).not_to include('Loomspan', 'secret', key)
      end
      old = JSON.parse(redis.get(cached))
      expect(Plugent::Assistant::Agent::EvidenceRechecker.new.valid?(context: context, sources: [], dependencies: old)).to be(false)
      result = Plugent::Assistant::Tools::SearchCatalogue.new.call(arguments: { 'query' => 'Loomspan' }, context: context)
      expect(result.dig(:data, :total_matches)).to eq(0)
      expect(result.to_json).not_to include('secret', key)
      redis.del(cached)
    end
  end

  it 'isolates tenant reads and enforces visibility and publication rules under real PostgreSQL RLS' do
    as_restricted_role do
      context_a = described_class.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      snapshot = context_a.with_read_access do |account|
        {
          account_id: account.id,
          drafts: Plugent::CatalogueItem.count,
          items: Plugent::Facts.source::CatalogueItem.pluck(:id),
          cross_item: Plugent::Facts.source::CatalogueItem.find_by(id: seeded[:visible_b].id),
          variants: Plugent::Facts.source::CatalogueVariant.pluck(:id),
          cross_variant: Plugent::Facts.source::CatalogueVariant.find_by(id: seeded[:variant_visible_b].id),
          knowledge: Plugent::Facts.source::KnowledgeEntry.pluck(:id),
          cross_knowledge: Plugent::Facts.source::KnowledgeEntry.find_by(id: seeded[:public_kb_b].id),
          settings: Plugent::Facts.source::BusinessSetting.pluck(:id),
          cross_setting: Plugent::Facts.source::BusinessSetting.find_by(id: seeded[:setting_b].id),
          profiles: Plugent::SetupProfile.count,
          imports: Plugent::ImportPreview.count
        }
      end

      expect(snapshot).to eq(
        account_id: shop_a.id,
        drafts: 0,
        items: [seeded[:visible_a].id],
        cross_item: nil,
        variants: [seeded[:variant_visible_a].id],
        cross_variant: nil,
        knowledge: [seeded[:public_kb_a].id],
        cross_knowledge: nil,
        settings: [seeded[:setting_a].id],
        cross_setting: nil,
        profiles: 0,
        imports: 0
      )
    end
  end

  it 'fails closed when tenant context is missing under the restricted runtime role' do
    as_restricted_role do
      counts = [Plugent::CatalogueItem, Plugent::CatalogueVariant, Plugent::KnowledgeEntry, Plugent::BusinessSetting].map(&:count)
      expect(counts).to eq([0, 0, 0, 0])
    end
  end

  it 'blocks all writes under AssistantContext and under raw assistant RLS even in a read-write transaction' do
    as_restricted_role do
      context_a = described_class.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      expect do
        context_a.with_read_access do
          Plugent::Facts.source::BusinessSetting.find(seeded[:setting_a].id).update!(delivery_fee_bdt: 999)
        end
      end.to raise_error(ActiveRecord::StatementInvalid, /read-only transaction/i)

      expect do
        Account.transaction do
          connection.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
          connection.execute("SELECT set_config('plugent.account_id', #{connection.quote(shop_a.id.to_s)}, true)")
          connection.execute("SELECT set_config('plugent.actor_id', '', true)")
          Plugent::CatalogueItem.create!(
            account_id: shop_a.id, kind: 'product', name: 'Injected Item', sku: 'INJ-1',
            price_mode: 'fixed', price_bdt: 100, stock: 1, status: 'visible'
          )
        end
      end.to raise_error(ActiveRecord::StatementInvalid, /row-level security policy/i)
    end
  end

  it 'enforces owner Test Chat authorization and blocks pending-deletion accounts' do
    as_restricted_role do
      expect { described_class.for_owner_preview(account_id: shop_a.id, actor: owner_b) }
        .to raise_error(Plugent::ShopContext::MissingMembership)
      expect { described_class.for_owner_preview(account_id: shop_a.id, actor: agent_a) }
        .to raise_error(Plugent::ShopContext::WriteDenied)
    end

    shop_a.update!(custom_attributes: { 'marked_for_deletion_at' => Time.current.iso8601 })
    as_restricted_role do
      expect { described_class.for_owner_preview(account_id: shop_a.id, actor: owner_a) }
        .to raise_error(Plugent::ShopContext::DeletionPending)
    end
  end

  it 'checks membership again at read time and releases only detached data' do
    as_restricted_role do
      context = described_class.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      expect(context).to be_frozen
      expect(context.with_read_access { |shop| shop.frozen? && !shop.is_a?(ApplicationRecord) }).to be(true)
      expect { context.with_read_access { { items: Plugent::CatalogueItem.all } } }.to raise_error(described_class::InvalidContext)
      wrapper = Struct.new(:items)
      expect { context.with_read_access { wrapper.new(Plugent::CatalogueItem.all) } }.to raise_error(described_class::InvalidContext)
      owner_a.account_users.find_by!(account: shop_a).update!(role: :agent)
      expect { context.with_read_access { raise 'unexpected read' } }.to raise_error(described_class::AccountUnavailable)
    ensure
      owner_a.account_users.find_by!(account: shop_a).update!(role: :administrator)
    end
  end

  it 'reuses the same restricted connection across shops without leaking roles or allowing nested writes' do
    as_restricted_role do
      [[shop_a, owner_a], [shop_b, owner_b], [shop_a, owner_a]].each do |account, owner|
        context = described_class.for_owner_preview(account_id: account.id, actor: owner)
        ids = context.with_read_access do
          expect(Account.connection).to eq(connection)
          expect(connection.select_value('SHOW transaction_read_only')).to eq('on')
          expect { Plugent::ShopContext.with(account_id: account.id, actor: owner) { nil } }.to raise_error(/top-level/)
          Plugent::Facts.source::CatalogueItem.distinct.pluck(:account_id)
        end
        expect(ids).to eq([account.id])
        expect(Plugent::CatalogueItem.count).to eq(0)
      end
    end
  end

  it 'does not expose unverified account-id context factories or public direct initialization' do
    expect(described_class).not_to respond_to(:for_account)
    expect { described_class.new(account_id: shop_a.id, shop_name: shop_a.name, channel: 'test_chat', actor_type: :service) }
      .to raise_error(NoMethodError)
  end
end
