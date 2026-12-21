# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261209094730_add_plugent_delivery_zone_fees')

RSpec.describe 'Plugent database foundation (P2.1-01)', type: :model do
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }

  describe AddPlugentDeliveryZoneFees do
    it 'runs idempotently when delivery zone fee columns already exist and supports down/up' do
      migration = described_class.new
      migration.verbose = false

      expect { migration.migrate(:up) }.not_to raise_error
      expect(connection.column_exists?('plugent.business_settings', :delivery_fee_inside_dhaka_bdt)).to be(true)
      expect(connection.column_exists?('plugent.business_settings', :delivery_fee_outside_dhaka_bdt)).to be(true)

      migration.migrate(:down)
      expect(connection.column_exists?('plugent.business_settings', :delivery_fee_inside_dhaka_bdt)).to be(false)
      expect(connection.column_exists?('plugent.business_settings', :delivery_fee_outside_dhaka_bdt)).to be(false)

      migration.migrate(:up)
      expect(connection.column_exists?('plugent.business_settings', :delivery_fee_inside_dhaka_bdt)).to be(true)
      expect(connection.column_exists?('plugent.business_settings', :delivery_fee_outside_dhaka_bdt)).to be(true)
    ensure
      unless connection.column_exists?('plugent.business_settings', :delivery_fee_inside_dhaka_bdt)
        connection.add_column('plugent.business_settings', :delivery_fee_inside_dhaka_bdt, :decimal, precision: 12, scale: 2)
      end
      unless connection.column_exists?('plugent.business_settings', :delivery_fee_outside_dhaka_bdt)
        connection.add_column('plugent.business_settings', :delivery_fee_outside_dhaka_bdt, :decimal, precision: 12, scale: 2)
      end
      # Re-adding the columns changes SELECT * result order for prepared queries.
      Plugent::BusinessSetting.reset_column_information
    end
  end

  describe 'SchemaDumper Plugent helpers' do
    it 'emits every required Plugent schema helper in dependency order' do
      io = StringIO.new
      ActiveRecord::SchemaDumper.dump(ActiveRecord::Base.connection_pool, io)
      dumped = io.string

      expected_helpers = [
        'PlugentCatalogueSchemaV1.install(connection, force: :cascade)',
        'PlugentSetupSchemaV1.install(connection, force: :cascade)',
        'PlugentImportSchemaV1.install(connection, force: :cascade)',
        'PlugentCatalogueDetailsSchemaV1.install(connection, force: :cascade)',
        'PlugentLlmSpendSchemaV1.install(connection, force: :cascade)',
        'PlugentLlmControlsSchemaV1.install(connection, force: :cascade)',
        'PlugentKnowledgeGapsSchemaV1.install(connection, force: :cascade)',
        'PlugentImportRetentionV1.install(connection)',
        'PlugentCataloguePhotoSchemaV1.install(connection)',
        'PlugentKnowledgePublicationSchemaV1.install(connection)',
        'PlugentAssistantPreferencesSchemaV1.install(connection)',
        'PlugentKnowledgeAliasesSchemaV1.install(connection)',
        'PlugentAssistantRuntimeSchemaV1.install(connection)',
        'PlugentShopFieldsSchemaV1.install(connection, force: :cascade)',
        'PlugentFeeConfirmationSchemaV1.install(connection)',
        'PlugentOptionOrderSchemaV1.install(connection)',
        'PlugentKnowledgeScopeSchemaV1.install(connection)',
        'PlugentOwnerCatalogueV1.install(connection)',
        'PlugentPublicationVersionSchemaV1.install(connection, force: :cascade)',
        'PlugentPreviewTranscriptSchemaV1.install(connection, force: :cascade)',
        'PlugentPublicationBoundaryV1.install(connection)',
        'PlugentSearchEmbeddingsSchemaV1.install(connection, force: :cascade)',
        'PlugentLlmCacheUsageSchemaV1.install(connection)'
      ]

      positions = expected_helpers.map { |helper| dumped.index(helper) }
      expect(positions).to all(be_a(Integer)), "Missing helpers from schema dump:\n#{dumped.lines.last(30).join}"
      expect(positions).to eq(positions.sort)
    end
  end

  describe 'ops/local/phase1-runtime.sql photo embedding grants' do
    let(:role_name) { "plugent_p21_grant_test_role_#{Process.pid}" }
    let(:runtime_sql_path) { Rails.root.join('../ops/local/phase1-runtime.sql') }

    after do
      connection.execute('RESET ROLE')
      connection.execute("DROP OWNED BY #{role_name}") if role_exists?(role_name)
      connection.execute("DROP ROLE IF EXISTS #{role_name}")
    end

    def role_exists?(name)
      connection.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{connection.quote(name)}").present?
    end

    def create_restricted_role_from_phase1_sql!
      reset_restricted_role!
      grant_public_schema_access!
      apply_phase1_runtime_grants!
    end

    def reset_restricted_role!
      connection.execute("DROP OWNED BY #{role_name}") if role_exists?(role_name)
      connection.execute("DROP ROLE IF EXISTS #{role_name}")
      connection.execute("CREATE ROLE #{role_name} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
    end

    def grant_public_schema_access!
      connection.execute("GRANT USAGE, CREATE ON SCHEMA public TO #{role_name}")
      connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{role_name}")
      connection.execute("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO #{role_name}")
    end

    def apply_phase1_runtime_grants!
      File.readlines(runtime_sql_path).map(&:strip).select { |line| line.start_with?('GRANT ') }.each do |statement|
        connection.execute(statement.gsub('gate1_runtime', role_name))
      end
    end

    it 'permits only the intended photo embedding update and denies modifying image bytes' do
      create_restricted_role_from_phase1_sql!

      account = create(:account)
      owner = create(:user, account: account, role: :administrator)
      image_id = nil

      Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        item = Plugent::CatalogueItem.create!(
          account_id: account.id, kind: 'product', name: 'Grant Test Coat', sku: 'GRNT-01',
          price_mode: 'fixed', price_bdt: 1200, stock: 3, status: 'visible'
        )
        image = Plugent::CatalogueImage.create!(
          account_id: account.id, catalogue_item_id: item.id, bytes: 'img', byte_count: 3
        )
        image_id = image.id
      end

      begin
        connection.execute("SET ROLE #{role_name}")
        role_flags = connection.select_rows('SELECT current_user, rolsuper, rolbypassrls FROM pg_roles WHERE rolname = current_user').first
        expect(role_flags).to eq([role_name, false, false])

        Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
          image = Plugent::CatalogueImage.lock.find_by!(account_id: account.id, id: image_id)
          image.update!(
            photo_embedding: Array.new(512, 0.01),
            photo_embedding_version: 'clip-vit-b32-v1',
            photo_embedding_digest: 'a' * 64
          )
          expect(image.reload.photo_embedding_version).to eq('clip-vit-b32-v1')
        end

        expect do
          Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
            image = Plugent::CatalogueImage.find_by!(account_id: account.id, id: image_id)
            image.update!(bytes: 'evil', byte_count: 4)
          end
        end.to raise_error(ActiveRecord::StatementInvalid, /permission denied/i)
      ensure
        connection.execute('RESET ROLE')
        Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
          Plugent::CatalogueImage.where(account_id: account.id).delete_all
          Plugent::CatalogueItem.where(account_id: account.id).delete_all
        end
        owner.account_users.delete_all
        owner.destroy!
        account.destroy!
      end
    end
  end
end
