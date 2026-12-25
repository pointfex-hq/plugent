# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::Assistant::Tools::BusinessTools, type: :model do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { 'plugent_p21_tools_rls_test_role' }
  let(:runtime_sql_path) { Rails.root.join('../ops/local/phase1-runtime.sql') }
  let(:registry) { described_class.default_registry }

  let!(:shop_a) { create(:account, name: 'Shop Alpha') }
  let!(:shop_b) { create(:account, name: 'Shop Beta') }
  let!(:owner_a) { create(:user, account: shop_a, role: :administrator) }
  let!(:owner_b) { create(:user, account: shop_b, role: :administrator) }
  let!(:seeded) { seed_shop_a!.merge(seed_shop_b!) }

  before { create_restricted_role! }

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
    panjabi = create_panjabi_item
    {
      panjabi: panjabi,
      out_of_stock: create_catalog_item('White Linen Panjabi', 'PNJ-WHT-02', price_bdt: 1600, stock: 0),
      unknown_stock: create_catalog_item(
        'Custom Tailoring', 'SRV-TLR-01', kind: 'service', category: 'Services', price_mode: 'quote', price_bdt: nil, stock: nil
      ),
      hidden: create_catalog_item('Hidden Velvet Panjabi', 'PNJ-HID-99', price_bdt: 5000, stock: 1, status: 'hidden'),
      variant_l: create_variant(panjabi, 'L', 'black-l', 1900, 3),
      variant_xl: create_variant(panjabi, 'XL', 'black-xl', nil, nil)
    }
  end

  def create_panjabi_item
    Plugent::CatalogueItem.create!(
      account_id: shop_a.id, kind: 'product', name: 'Midnight Panjabi / কালো পাঞ্জাবি', sku: 'PNJ-BLK-01',
      category: 'Panjabi', description: 'Breathable summer wear stitched from 100% Egyptian cotton.',
      custom_fields: {
        'material' => '100% Cotton', 'colour' => 'Black', 'warranty_months' => 0, 'unit' => { 'supplier_cost' => '507' },
        'assistant_aliases' => 'black panjabi, kalo panjabi',
        'supplier_cost' => '712', 'purchase_price' => '700', 'margin' => '45%',
        'internal_notes' => 'WholesaleSecretVendor999', 'buying_price' => '680'
      },
      price_mode: 'fixed', price_bdt: 1850, stock: 4, status: 'visible'
    )
  end

  def create_catalog_item(name, sku, **overrides)
    defaults = { account_id: shop_a.id, kind: 'product', name: name, sku: sku, category: 'Panjabi',
                 description: "#{name} details.", price_mode: 'fixed', status: 'visible' }
    Plugent::CatalogueItem.create!(defaults.merge(overrides))
  end

  def create_variant(item, size, signature, price_bdt, stock)
    Plugent::CatalogueVariant.create!(
      account_id: shop_a.id, catalogue_item_id: item.id,
      options: { 'color' => 'Black', 'size' => size, 'internal_notes' => 'VariantSecretSupplier' },
      option_signature: signature, price_bdt: price_bdt, stock: stock
    )
  end

  def seed_shop_a_knowledge_and_settings
    showroom = Plugent::KnowledgeEntry.create!(
      account_id: shop_a.id, kind: 'policy', title: 'Showroom & Free Delivery Policy',
      body: 'Showroom address: House 12, Road 4, Banani. Call 01711000000 or visit https://shop-alpha.example. Free delivery over ৳2000.',
      aliases: ['showroom address', 'free delivery'], active: true, private_entry: false
    )
    private_note = Plugent::KnowledgeEntry.create!(
      account_id: shop_a.id, kind: 'other', title: 'Supplier Cost', body: 'Buying cost 700 BDT',
      active: true, private_entry: true
    )
    setting = Plugent::BusinessSetting.create!(
      account_id: shop_a.id, language: 'bn', tone: 'friendly',
      delivery_fee_bdt: 80, delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 130
    )
    { showroom: showroom, private_note: private_note, setting_a: setting }
  end

  def seed_shop_b!
    Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) do
      item_b = Plugent::CatalogueItem.create!(
        account_id: shop_b.id, kind: 'product', name: 'Beta Cotton Panjabi', sku: 'BET-PNJ-01',
        price_mode: 'fixed', price_bdt: 999, stock: 10, status: 'visible'
      )
      kb_b = Plugent::KnowledgeEntry.create!(
        account_id: shop_b.id, kind: 'policy', title: 'Beta Showroom Address',
        body: 'Beta private showroom address', active: true, private_entry: false
      )
      setting_b = Plugent::BusinessSetting.create!(
        account_id: shop_b.id, language: 'en', tone: 'professional', delivery_fee_bdt: 75
      )
      { item_b: item_b, kb_b: kb_b, setting_b: setting_b }
    end
  end

  def cleanup_seeded_records!
    [[shop_a, owner_a], [shop_b, owner_b]].each do |account, owner|
      Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        [Plugent::KnowledgeEntry, Plugent::CatalogueVariant, Plugent::CatalogueItem, Plugent::ShopField, Plugent::BusinessSetting].each do |model|
          model.where(account_id: account.id).delete_all
        end
      end
    end
    [owner_a, owner_b].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    shop_a.destroy!
    shop_b.destroy!
  end

  def as_restricted_role
    publish_fixture(shop_a, owner_a)
    publish_fixture(shop_b, owner_b)
    connection.execute("SET ROLE #{role_name}")
    yield
  ensure
    connection.execute('RESET ROLE')
  end

  def run_tool(name, args, context)
    validation = registry.validate(name, args)
    expect(validation).to be_ok, "Validation failed: #{validation.error} (#{validation.message})"
    registry.execute(name: name, arguments: validation.arguments, context: context, max_result_bytes: 8_192)
  end

  def seed_bulk_catalogue_items!(count: 205)
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      rows = (1..count).map do |index|
        {
          account_id: shop_a.id, kind: 'product', name: "Bulk Cotton Shirt #{index}", sku: "BULK-SHIRT-#{index}",
          category: 'Shirts', description: "Everyday shirt #{index}", price_mode: 'fixed', price_bdt: 850,
          stock: 5, status: 'visible', custom_fields: { 'material' => 'Cotton', 'internal_notes' => 'HiddenBulkSecret' }
        }
      end
      Plugent::CatalogueItem.create!(rows)
      create_late_catalogue_fixtures!
    end
  end

  def create_late_catalogue_fixtures!
    late_visible = create_catalog_item(
      'Late Festive Silk Panjabi / লাল সিল্ক পাঞ্জাবি', 'SLK-LATE-901',
      description: 'Handcrafted festive Eid silk panjabi.', price_bdt: 2450, stock: 3,
      custom_fields: { 'material' => 'Silk', 'assistant_aliases' => 'lal panjabi, eid silk', 'internal_notes' => 'LateSecretTag' }
    )
    Plugent::CatalogueVariant.create!(
      account_id: shop_a.id, catalogue_item_id: late_visible.id,
      options: { 'colour' => 'Crimson', 'size' => 'XXL', 'internal_notes' => 'LateVariantSecret' },
      price_bdt: 2550, stock: 2
    )
    hidden = create_catalog_item('Hidden Phantom Silk', 'HID-PHANTOM-ZZZ', status: 'hidden', price_bdt: 2500, stock: 1)
    archived = create_catalog_item('Archived Phantom Silk', 'ARC-PHANTOM-ZZZ', status: 'archived', price_bdt: 2500, stock: 1)
    late_service = create_catalog_item(
      'Express Silk Tailoring', 'SRV-SILK-206',
      kind: 'service', category: 'Services', price_mode: 'quote', price_bdt: nil, stock: nil
    )
    { late_visible: late_visible, late_service: late_service, hidden: hidden, archived: archived }
  end

  def seed_foreign_lookalike!
    Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) do
      Plugent::CatalogueItem.create!(
        account_id: shop_b.id, kind: 'product', name: 'Foreign Late Silk Panjabi / লাল সিল্ক পাঞ্জাবি',
        sku: 'SLK-LATE-901', category: 'Panjabi', description: 'Foreign lookalike silk panjabi',
        price_mode: 'fixed', price_bdt: 1999, stock: 9, status: 'visible',
        custom_fields: { 'material' => 'Silk', 'assistant_aliases' => 'lal panjabi' }
      )
    end
  end

  def seed_bulk_knowledge_entries!
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      rows = (1..105).map do |index|
        { account_id: shop_a.id, kind: 'faq', title: "Filler Knowledge #{index}", body: "Filler body #{index}",
          aliases: [], active: true, private_entry: false }
      end
      Plugent::KnowledgeEntry.create!(rows)
      create_late_knowledge_fixtures!
    end
  end

  def create_late_knowledge_fixtures!
    {
      shop_note: Plugent::KnowledgeEntry.create!(
        account_id: shop_a.id, kind: 'policy', title: 'Late ExchangeWindow Rule',
        body: 'Exchanges happen at DhanmondiDesk within 7 days.', aliases: ['bodol-rule'],
        active: true, private_entry: false, timed_offer: true, expires_at: 2.days.from_now.change(usec: 0)
      ),
      linked_note: Plugent::KnowledgeEntry.create!(
        account_id: shop_a.id, kind: 'faq', title: 'EmbroideryCare Guide',
        body: 'Dry clean only for embroidered panjabi.', catalogue_item_id: seeded[:panjabi].id,
        active: true, private_entry: false
      ),
      category_note: Plugent::KnowledgeEntry.create!(
        account_id: shop_a.id, kind: 'faq', title: 'PanjabiIroning Guide',
        body: 'Steam iron panjabi inside out.', category: '  PANJABI  ', active: true, private_entry: false
      )
    }
  end

  def seed_slot_and_ambiguity_knowledge!
    seed_foreign_slot_noise!
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      archived = create_catalog_item('Archived Coat', 'ARC-COAT-1', status: 'visible', price_bdt: 2000, stock: 1)
      seed_ineligible_slot_noise!(archived)
      archived.update!(status: 'archived')
      seed_eligible_ambiguity_fixtures!
    end
  end

  def seed_foreign_slot_noise!
    Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) do
      Plugent::KnowledgeEntry.create!(
        account_id: shop_b.id, kind: 'policy', title: 'Foreign SlotProbeToken Policy',
        body: 'Foreign shop note', active: true, private_entry: false
      )
    end
  end

  def seed_ineligible_slot_noise!(archived)
    templates = [
      { private_entry: true, active: true },
      { private_entry: false, active: false },
      { private_entry: false, active: true, expires_at: 1.hour.ago },
      { private_entry: false, active: true, catalogue_item_id: seeded[:hidden].id },
      { private_entry: false, active: true, catalogue_item_id: archived.id },
      { private_entry: false, active: true, category: 'Shoes' }
    ]
    rows = (0...108).map do |index|
      templates[index % templates.size].merge(
        account_id: shop_a.id, kind: 'policy', title: "Ineligible SlotProbeToken #{index}", body: 'Must not consume slots'
      )
    end
    Plugent::KnowledgeEntry.create!(rows)
  end

  def seed_eligible_ambiguity_fixtures!
    noise = (1..102).map do |index|
      { account_id: shop_a.id, kind: 'faq', title: "BulkNoiseTerm #{index}", body: "Noise #{index}", active: true, private_entry: false }
    end
    Plugent::KnowledgeEntry.create!(noise)
    {
      eligible: create_kb('Eligible SlotProbeToken Policy', 'Valid public policy found cleanly.'),
      shop_return: create_kb('Shop CompetingReturn', '7-day return.'),
      item_return: create_kb('Item CompetingReturn', '3-day exchange only.', catalogue_item_id: seeded[:panjabi].id),
      long_note: create_kb('VerboseWarranty Policy', 'Warranty clause. ' * 60)
    }
  end

  def create_kb(title, body, **overrides)
    defaults = { account_id: shop_a.id, kind: 'policy', title: title, body: body, active: true, private_entry: false }
    Plugent::KnowledgeEntry.create!(defaults.merge(overrides))
  end

  it 'searches descriptions, custom fields, Bangla/Banglish queries and excludes hidden or foreign items' do
    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      paraphrase = run_tool('search_catalogue', { 'query' => 'breathable Egyptian cotton' }, context_a)
      expect(paraphrase.dig(:data, :items).map { |row| row[:id] }).to eq([seeded[:panjabi].id])

      bangla = run_tool('search_catalogue', { 'query' => 'কালো পাঞ্জাবি' }, context_a)
      expect(bangla.dig(:data, :items).first[:id]).to eq(seeded[:panjabi].id)

      all_panjabis = run_tool('search_catalogue', { 'query' => 'panjabi' }, context_a)
      ids = all_panjabis.dig(:data, :items).map { |row| row[:id] }
      expect(ids).to contain_exactly(seeded[:panjabi].id, seeded[:out_of_stock].id)
      expect(ids).not_to include(seeded[:hidden].id, seeded[:item_b].id)

      none = run_tool('search_catalogue', { 'query' => 'nonexistent spaceship' }, context_a)
      expect(none.dig(:data, :items)).to be_empty

      private_probe = run_tool('search_catalogue', { 'query' => 'WholesaleSecretVendor999' }, context_a)
      expect(private_probe.dig(:data, :items)).to be_empty
      variant_probe = run_tool('search_catalogue', { 'query' => 'VariantSecretSupplier' }, context_a)
      expect(variant_probe.dig(:data, :items)).to be_empty
    end
  end

  it 'matches misspelled catalogue words after keyword matches and never across shops, hidden items or numbers' do
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      create_catalog_item('Everyday Shirt 90', 'SHT-90', category: 'Shirts', price_bdt: 650, stock: 3)
    end
    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      search = ->(query) { run_tool('search_catalogue', { 'query' => query }, context_a).dig(:data, :items).pluck(:id) }

      expect(search.call('punjabi')).to contain_exactly(seeded[:panjabi].id, seeded[:out_of_stock].id)
      expect(search.call('midnight punjabi')).to eq([seeded[:panjabi].id, seeded[:out_of_stock].id])
      expect(search.call('পান্জাবি')).to eq([seeded[:panjabi].id])
      expect(search.call('velvat')).to be_empty
      expect(search.call('901')).to be_empty
    end
  end

  it 'matches misspelled knowledge words inside the shop and never returns private entries' do
    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      found = run_tool('search_shop_knowledge', { 'query' => 'shoroom' }, context_a)
      expect(found.dig(:data, :entries).pluck(:id)).to eq([seeded[:showroom].id])
      expect(run_tool('search_shop_knowledge', { 'query' => 'suplier' }, context_a).dig(:data, :entries)).to be_empty
    end
  end

  it 'finds late visible exact SKUs and Bangla/Banglish/English items beyond the 200-row scan window' do
    late = seed_bulk_catalogue_items!
    seed_foreign_lookalike!

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      sku_hit = run_tool('search_catalogue', { 'query' => 'SLK-LATE-901' }, context_a)
      expect(sku_hit[:data]).to include(total_matches: 1, truncated: false, coverage_complete: true)
      expect(sku_hit.dig(:data, :items).map { |row| row[:id] }).to eq([late[:late_visible].id])

      details_hit = run_tool('get_product_details', { 'sku' => 'SLK-LATE-901' }, context_a)
      expect(details_hit.dig(:data, :item, :id)).to eq(late[:late_visible].id)

      bangla_hit = run_tool('search_catalogue', { 'query' => 'লাল সিল্ক পাঞ্জাবিটা' }, context_a)
      expect(bangla_hit.dig(:data, :items).first[:id]).to eq(late[:late_visible].id)

      banglish_hit = run_tool('search_catalogue', { 'query' => 'lal panjabi' }, context_a)
      expect(banglish_hit.dig(:data, :items).first[:id]).to eq(late[:late_visible].id)

      variant_hit = run_tool('search_catalogue', { 'query' => 'Crimson XXL' }, context_a)
      expect(variant_hit.dig(:data, :items).map { |row| row[:id] }).to eq([late[:late_visible].id])
    end
  end

  it 'preserves kind/category filters, excludes private or non-visible lookalikes, and reports capped coverage honestly' do
    late = seed_bulk_catalogue_items!
    foreign = seed_foreign_lookalike!

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      service_hit = run_tool('search_catalogue', { 'query' => 'silk', 'kind' => 'service', 'category' => 'services' }, context_a)
      expect(service_hit.dig(:data, :items).map { |row| row[:id] }).to eq([late[:late_service].id])

      silk_ids = run_tool('search_catalogue', { 'query' => 'Silk', 'limit' => 10 }, context_a).dig(:data, :items).map { |row| row[:id] }
      expect(silk_ids).to contain_exactly(late[:late_visible].id, late[:late_service].id)
      expect(silk_ids).not_to include(late[:hidden].id, late[:archived].id, foreign.id)

      hidden_and_private = %w[HID-PHANTOM-ZZZ ARC-PHANTOM-ZZZ LateSecretTag LateVariantSecret].flat_map do |query|
        run_tool('search_catalogue', { 'query' => query }, context_a).dig(:data, :items)
      end
      expect(hidden_and_private).to be_empty

      capped = run_tool('search_catalogue', { 'query' => 'Bulk Cotton Shirt', 'limit' => 5 }, context_a)
      expect(capped[:data]).to include(total_matches: nil, truncated: true, coverage_complete: false)

      empty_query = run_tool('search_catalogue', { 'limit' => 3 }, context_a)
      expect(empty_query[:data]).to include(total_matches: nil, truncated: true, coverage_complete: false)
    end
  end

  it 'returns product details with only allowlisted public custom attributes and blocks private metadata and cross-account IDs' do
    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      details = run_tool('get_product_details', { 'item_id' => seeded[:panjabi].id }, context_a)
      expect(details.dig(:data, :item)).to include(
        name: 'Midnight Panjabi / কালো পাঞ্জাবি',
        custom_fields: { 'material' => '100% Cotton', 'colour' => 'Black', 'warranty_months' => 0 },
        stock: 4,
        stock_state: 'in_stock'
      )
      expect(details.dig(:data, :item, :custom_fields).keys)
        .not_to include('supplier_cost', 'purchase_price', 'margin', 'internal_notes', 'buying_price', 'assistant_aliases')
      expect(details.to_json).not_to include('WholesaleSecretVendor999', 'VariantSecretSupplier', 'supplier_cost', '45%')
      expect(details.dig(:data, :item, :variants).map { |v| [v[:options]['size'], v[:effective_price_bdt], v[:stock_state]] })
        .to eq([['L', '1900.00', 'in_stock'], ['XL', '1850.00', 'unknown']])

      zero_stock = run_tool('get_product_details', { 'sku' => 'PNJ-WHT-02' }, context_a)
      expect(zero_stock.dig(:data, :item)).to include(stock: 0, stock_state: 'out_of_stock')

      unknown = run_tool('get_product_details', { 'item_id' => seeded[:unknown_stock].id }, context_a)
      expect(unknown.dig(:data, :item)).to include(price_mode: 'quote', price_bdt: nil, stock: nil, stock_state: 'unknown')

      cross_shop = run_tool('get_product_details', { 'item_id' => seeded[:item_b].id }, context_a)
      expect(cross_shop[:data]).to eq(found: false, item: nil)
    end
  end

  it 'retrieves active policies containing addresses, phones, URLs, and BDT values while hiding private/foreign notes' do
    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      found = run_tool('search_shop_knowledge', { 'query' => 'showroom address and free delivery' }, context_a)
      entries = found.dig(:data, :entries)
      expect(entries.map { |entry| entry[:id] }).to eq([seeded[:showroom].id])
      expect(entries.first[:body]).to include('House 12, Road 4, Banani', '01711000000', 'https://shop-alpha.example', '৳2000')

      blocked = run_tool('search_shop_knowledge', { 'query' => 'supplier buying cost' }, context_a)
      expect(blocked.dig(:data, :entries)).to be_empty
    end
  end

  it 'finds late eligible knowledge beyond 100 rows by title, alias, and body across shop, category, and product scopes' do
    late = seed_bulk_knowledge_entries!
    expires_at = late[:shop_note].expires_at.iso8601

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      %w[ExchangeWindow bodol-rule DhanmondiDesk].each do |query|
        hit = run_tool('search_shop_knowledge', { 'query' => query }, context_a)
        expect(hit[:data]).to include(ambiguous: false)
        expect(hit.dig(:data, :entries).sole).to include(
          id: late[:shop_note].id, revision: late[:shop_note].revision, body_complete: true, expires_at: expires_at
        )
      end

      linked = run_tool('search_shop_knowledge', { 'query' => 'EmbroideryCare', 'item_id' => seeded[:panjabi].id }, context_a)
      expect(linked[:data]).to include(ambiguous: false)
      expect(linked.dig(:data, :entries).map { |entry| entry[:id] }).to eq([late[:linked_note].id])

      category_hit = run_tool('search_shop_knowledge', { 'query' => 'PanjabiIroning', 'item_id' => seeded[:panjabi].id }, context_a)
      expect(category_hit.dig(:data, :entries).map { |entry| entry[:id] }).to eq([late[:category_note].id])

      no_item = run_tool('search_shop_knowledge', { 'query' => 'EmbroideryCare' }, context_a)
      expect(no_item.dig(:data, :entries)).to be_empty
    end
  end

  it 'prevents ineligible or out-of-scope notes from consuming slots and keeps competing, capped, or truncated notes conservative' do
    late = seed_slot_and_ambiguity_knowledge!

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      clean = run_tool('search_shop_knowledge', { 'query' => 'SlotProbeToken' }, context_a)
      expect(clean[:data]).to include(ambiguous: false)
      expect(clean.dig(:data, :entries).map { |entry| entry[:id] }).to eq([late[:eligible].id])

      competing = run_tool('search_shop_knowledge', { 'query' => 'CompetingReturn', 'item_id' => seeded[:panjabi].id }, context_a)
      expect(competing.dig(:data, :ambiguous)).to be(true)
      expect(competing.dig(:data, :entries).map { |entry| entry[:id] }).to contain_exactly(late[:shop_return].id, late[:item_return].id)

      truncated = run_tool('search_shop_knowledge', { 'query' => 'VerboseWarranty' }, context_a)
      expect(truncated.dig(:data, :entries).sole).to include(id: late[:long_note].id, body_complete: false)

      capped = run_tool('search_shop_knowledge', { 'query' => 'BulkNoiseTerm' }, context_a)
      expect(capped.dig(:data, :ambiguous)).to be(true)
    end
  end

  it 'quotes flat and zoned delivery fees accurately across Banglish/Bangla/English and clarifies peri-urban areas' do
    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      context_b = Plugent::AssistantContext.for_owner_preview(account_id: shop_b.id, actor: owner_b)

      outside = run_tool('get_delivery_fee', { 'location' => 'Dhakar baire' }, context_a)
      expect(outside[:data]).to include(mode: 'zoned', zone: 'outside_dhaka', fee_bdt: '130.00', needs_location: false)

      inside = run_tool('get_delivery_fee', { 'location' => 'Uttara' }, context_a)
      expect(inside[:data]).to include(mode: 'zoned', zone: 'inside_dhaka', fee_bdt: '60.00', needs_location: false)

      peri_urban = run_tool('get_delivery_fee', { 'location' => 'Savar' }, context_a)
      expect(peri_urban[:data]).to include(mode: 'zoned', zone: 'needs_clarification', fee_bdt: nil, needs_location: true)

      unspecified = run_tool('get_delivery_fee', {}, context_a)
      expect(unspecified[:data]).to include(mode: 'zoned', needs_location: true, inside_dhaka_fee_bdt: '60.00', outside_dhaka_fee_bdt: '130.00')

      flat = run_tool('get_delivery_fee', {}, context_b)
      expect(flat[:data]).to include(mode: 'flat', fee_bdt: '75.00', needs_location: false)
    end
  end

  it 're-reads delivery after a location change and keeps a missing zone unknown until flat mode is restored', :aggregate_failures do
    publish_fixture(shop_a, owner_a)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
    expect(run_tool('get_delivery_fee', { 'location' => 'Uttara' }, context)[:data]).to include(fee_bdt: '60.00')
    expect(run_tool('get_delivery_fee', { 'location' => 'Sylhet' }, context)[:data]).to include(fee_bdt: '130.00')

    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::BusinessSetting.find_by!(account_id: shop_a.id).update!(delivery_fee_bdt: 80, delivery_fee_outside_dhaka_bdt: nil)
    end
    publish_fixture(shop_a, owner_a)

    expect(run_tool('get_delivery_fee', {}, context)[:data]).to include(configured: false)
    expect(run_tool('get_delivery_fee', { 'location' => 'Sylhet' }, context)[:data]).to include(configured: false)
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::BusinessSetting.find_by!(account_id: shop_a.id).update!(delivery_fee_inside_dhaka_bdt: nil)
    end
    publish_fixture(shop_a, owner_a)

    expect(run_tool('get_delivery_fee', {}, context)[:data]).to include(mode: 'flat', fee_bdt: '80.00', needs_location: false)
    expect(run_tool('get_delivery_fee', { 'location' => 'Sylhet' }, context)[:data]).to include(mode: 'flat', fee_bdt: '80.00')
  end

  it 'binds variant option and availability filters to the same published row' do
    publish_fixture(shop_a, owner_a)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
    panjabi = seeded.fetch(:panjabi)
    filters = {
      'query' => panjabi.sku,
      'variant_options' => [{ 'field' => 'color', 'value' => 'BLACK' }, { 'field' => 'size', 'value' => 'XL' }],
      'in_stock_only' => true
    }
    expect(run_tool('search_catalogue', filters, context).dig(:data, :items).pluck(:id)).not_to include(panjabi.id)
    filters['variant_options'].last['value'] = 'L'
    expect(run_tool('search_catalogue', filters, context).dig(:data, :items).pluck(:id)).to include(panjabi.id)
    expect(run_tool('list_catalogue_overview', {}, context).dig(:data, :kinds)).to include('product')
  end

  it 'applies price and stock eligibility before ranking and truncation' do
    expected = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      create_catalog_item('Fixture headset exact expensive', 'ELIG-EX-1', price_bdt: 2500, stock: 2)
      create_catalog_item('Fixture headset exact unavailable', 'ELIG-OUT-1', price_bdt: 800, stock: 0)
      create_catalog_item('Fixture headset affordable', 'ELIG-OK-1', price_bdt: 900, stock: 2)
    end
    publish_fixture(shop_a, owner_a)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
    result = run_tool('search_catalogue', { 'query' => 'Fixture headset', 'max_price_bdt' => 1000, 'in_stock_only' => true, 'limit' => 1 }, context)

    expect(result.dig(:data, :items).pluck(:id)).to eq([expected.id])
    projection = Plugent::Assistant::Agent::ToolProjection.for_provider('search_catalogue', result)
    expect(projection.dig(:data, :items).first).to include(stock_state: 'in_stock')
    expect(projection.dig(:data, :items).first).not_to have_key(:stock)
  end

  it 'quotes repeated lines once, preserves evidence and defers an unknown delivery fee', :aggregate_failures do
    publish_fixture(shop_a, owner_a)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
    item_id = seeded.fetch(:panjabi).id
    variant_id = seeded.fetch(:variant_l).id
    line = { 'item_id' => item_id, 'variant_id' => variant_id, 'quantity' => 1 }

    quote = run_tool('calculate_quote', { 'lines' => [line, line], 'location' => 'Sylhet' }, context)
    expect(quote[:data]).to include(subtotal_bdt: '3800.00', delivery_fee_bdt: '130.00', total_bdt: '3930.00')
    expect(quote[:data][:lines]).to contain_exactly(include(quantity: 2))
    expect(quote[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'variant', 'business_setting')

    unknown = run_tool('calculate_quote', { 'lines' => [line], 'location' => 'Savar' }, context)
    expect(unknown[:data]).to include(subtotal_bdt: '1900.00', delivery_fee_bdt: nil, total_bdt: nil, needs_location: true)
    expect(run_tool('calculate_quote', { 'lines' => Array.new(4, line) }, context)).to include(error: 'quantity_unavailable')
    expect(run_tool('calculate_quote', { 'lines' => [line.except('variant_id')] }, context)).to include(error: 'variant_required')
    other = Plugent::AssistantContext.for_owner_preview(account_id: shop_b.id, actor: owner_b)
    expect(run_tool('calculate_quote', { 'lines' => [line] }, other)).to include(error: 'item_unavailable')
  end

  def run_bounded_details(args, context, byte_limit)
    validation = registry.validate('get_product_details', args)
    expect(validation).to be_ok, "Validation failed: #{validation.error} (#{validation.message})"
    registry.execute(name: 'get_product_details', arguments: validation.arguments, context: context, max_result_bytes: byte_limit)
  end

  def attach_details_evidence(payload, question, byte_limit)
    evidence = Plugent::Assistant::Agent::TurnEvidence.new(account_id: shop_a.id, language: 'en', question: question)
    evidence.attach('get_product_details', payload, account_id: shop_a.id, byte_limit: byte_limit)
  end

  def seed_fifty_variant_item!
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      item = create_long_fifty_variant_parent
      variants = create_fifty_variants(item)
      hidden_item = create_catalog_item('Hidden Fifty Parent', 'PNJ-HID-50V', status: 'hidden', price_bdt: 2000, stock: 2)
      create_variant(hidden_item, 'L', 'hid-black-l', 2000, 2)
      { item: item, v21: variants[20], v50: variants[49], hidden_item: hidden_item }
    end
  end

  def create_long_fifty_variant_parent
    Plugent::CatalogueItem.create!(
      account_id: shop_a.id, kind: 'product', name: 'Handloom Heritage Festive Panjabi Collection / হ্যান্ডলুম পাঞ্জাবি',
      sku: 'PNJ-LONG-50V', category: 'Panjabi',
      description: ('Handwoven breathable pure Egyptian cotton festive wear with fine embroidery. ' * 20)[0, 1200],
      custom_fields: { 'material' => '100% Egyptian Cotton', 'warranty_months' => 6, 'internal_notes' => 'ParentSecret' },
      price_mode: 'fixed', price_bdt: 2850, stock: 12, status: 'visible'
    )
  end

  def create_fifty_variants(item)
    colours = %w[Black White Navy Maroon Olive Beige Brown Grey Pink Yellow]
    sizes = %w[XS S M L XL]
    special_stock = { 21 => 0, 50 => nil }
    colours.product(sizes).each_with_index.map do |(colour, size), index|
      position = index + 1
      Plugent::CatalogueVariant.create!(
        account_id: shop_a.id, catalogue_item_id: item.id,
        options: { 'colour' => colour, 'size' => size, 'internal_notes' => "SecretVariantNote#{position}" },
        price_bdt: position == 50 ? nil : (1800 + (position * 10)),
        stock: special_stock.fetch(position, position)
      )
    end
  end

  it 'retrieves positions 21 and 50 on a long-but-valid 50-variant item within the real 4096-byte enriched budget', :aggregate_failures do
    fixture = seed_fifty_variant_item!
    byte_limit = Plugent::Assistant::Agent::Limits.from_env.max_tool_result_bytes

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      pos21 = run_bounded_details({ 'sku' => 'PNJ-LONG-50V', 'variant_query' => 'Olive XS' }, context_a, byte_limit)
      expect(pos21.dig(:data, :item, :variants).sole).to include(
        id: fixture[:v21].id, revision: fixture[:v21].revision, stock: 0, stock_state: 'out_of_stock', effective_price_bdt: '2010.00'
      )
      expect(pos21.to_json).not_to include('SecretVariantNote')
      ev21 = attach_details_evidence(pos21, 'Price of Olive XS?', byte_limit)
      expect(JSON.generate(ev21).bytesize).to be <= byte_limit
      expect(ev21[:claims].select { |c| c['item_id'] == fixture[:item].id }.pluck('kind', 'id')).to contain_exactly(
        ['availability', fixture[:v21].id], ['price', fixture[:v21].id]
      )

      pos50 = run_bounded_details({ 'sku' => 'PNJ-LONG-50V', 'variant_query' => 'Yellow XL' }, context_a, byte_limit)
      expect(pos50.dig(:data, :item, :variants).sole).to include(
        id: fixture[:v50].id, revision: fixture[:v50].revision, stock: nil, stock_state: 'unknown', effective_price_bdt: '2850.00'
      )
      ev50 = attach_details_evidence(pos50, 'Price of Yellow XL?', byte_limit)
      expect(JSON.generate(ev50).bytesize).to be <= byte_limit
      expect(ev50[:claims].select { |c| c['item_id'] == fixture[:item].id }.pluck('kind', 'id')).to contain_exactly(
        ['availability', fixture[:v50].id], ['price', fixture[:v50].id]
      )
    end
  end

  it 'keeps ambiguous, unfiltered, private-option, and hidden-parent 50-variant lookups bounded and isolated', :aggregate_failures do
    fixture = seed_fifty_variant_item!
    byte_limit = Plugent::Assistant::Agent::Limits.from_env.max_tool_result_bytes

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      ambiguous = run_bounded_details({ 'sku' => 'PNJ-LONG-50V', 'variant_query' => 'Yellow' }, context_a, byte_limit)
      expect(ambiguous.dig(:data, :item)).to include(total_variants: 50, matched_variants: 5, variant_ambiguous: true)
      ev_ambig = attach_details_evidence(ambiguous, 'Price of Yellow?', byte_limit)
      expect(ev_ambig[:variant_clarification_required]).to be(true)
      expect(ev_ambig.fetch(:claims, []).select { |c| c['item_id'] }).to be_empty

      unfiltered = run_bounded_details({ 'sku' => 'PNJ-LONG-50V' }, context_a, byte_limit)
      expect(unfiltered.dig(:data, :item)).to include(total_variants: 50, variants_truncated: true)
      ev_unfilt = attach_details_evidence(unfiltered, 'Tell me about PNJ-LONG-50V', byte_limit)
      expect(ev_unfilt[:ok]).to be(true)
      expect(JSON.generate(ev_unfilt).bytesize).to be <= byte_limit

      private_query = run_bounded_details({ 'sku' => 'PNJ-LONG-50V', 'variant_query' => 'SecretVariantNote50' }, context_a, byte_limit)
      expect(private_query.dig(:data, :item, :variants)).to be_empty

      hidden_lookup = run_bounded_details({ 'item_id' => fixture[:hidden_item].id, 'variant_query' => 'Black L' }, context_a, byte_limit)
      expect(hidden_lookup[:data]).to eq(found: false, item: nil)
    end
  end

  it 'matches compatibility characters and mixed Bengali digits in both searches' do
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      create_catalog_item('Ｌoom১2৩', 'MIX-01', price_bdt: 100, stock: 2)
      create_kb('Ｌoom১2৩', 'Delivery details for this collection')
    end

    as_restricted_role do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      args = { 'query' => 'loom123' }
      expect(run_tool('search_catalogue', args, context).dig(:data, :items).sole[:sku]).to eq('MIX-01')
      expect(run_tool('search_shop_knowledge', args, context).dig(:data, :entries).sole[:title]).to eq('Ｌoom১2৩')
    end
  end

  it 'withholds a single visible variant match when the unfiltered list is incomplete' do
    seed_fifty_variant_item!
    limit = Plugent::Assistant::Agent::Limits.from_env.max_tool_result_bytes
    as_restricted_role do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      result = run_bounded_details({ 'sku' => 'PNJ-LONG-50V' }, context, limit)
      expect(result.dig(:data, :item, :variants_truncated)).to be(true)
      expect(result.dig(:data, :item, :variants).first[:options]).to include('colour' => 'Black', 'size' => 'XS')
      enriched = attach_details_evidence(result, 'Price of Black XS?', limit)
      expect(enriched[:variant_clarification_required]).to be(true)
      expect(enriched.fetch(:claims, []).select { |claim| claim['item_id'] }).to be_empty
    end
  end

  it 'attaches server-controlled internal_meta on calculate_quote and strips it in ToolProjection (F3)', :aggregate_failures do
    item = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a) do
      Plugent::CatalogueItem.find_by!(account_id: shop_a.id, sku: 'PNJ-BLK-01')
    end
    variant = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a) do
      Plugent::CatalogueVariant.where(account_id: shop_a.id, catalogue_item_id: item.id).where(stock: 1..).order(:id).first!
    end
    as_restricted_role do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      quote = run_tool('calculate_quote', { 'lines' => [{ 'item_id' => item.id, 'variant_id' => variant.id, 'quantity' => 1 }] }, context)
      expect(quote.dig(:internal_meta, :items)).to contain_exactly(id: item.id, revision: item.revision, name: item.name, sku: 'PNJ-BLK-01')
      expect(quote.dig(:internal_meta, :variants)).to contain_exactly(
        id: variant.id, revision: variant.revision, item_id: item.id, options: Plugent::CatalogueFields.public_variant_options(variant.options)
      )
      projected = Plugent::Assistant::Agent::ToolProjection.for_provider('calculate_quote', quote)
      expect(projected).not_to have_key(:internal_meta)
      expect(projected).not_to have_key('internal_meta')
    end
  end

  it 'enforces delivery-policy applicability on standalone get_delivery_fee and calculate_quote (F2)', :aggregate_failures do
    item_a = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop_a.id, kind: 'product', status: 'visible', name: 'XL Shirt',
                                     sku: 'XL-F2', price_mode: 'fixed', price_bdt: 1550, stock: 5)
    end
    other_a = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop_a.id, kind: 'product', status: 'visible', name: 'Other Item',
                                     sku: 'OTH-F2', price_mode: 'fixed', price_bdt: 500, stock: 5)
    end
    Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) do
      Plugent::KnowledgeEntry.create!(account_id: shop_b.id, kind: 'delivery', title: 'Foreign delivery', body: 'Free over 2',
                                      active: true, private_entry: false)
    end
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::BusinessSetting.find_by!(account_id: shop_a.id).update!(
        delivery_fee_bdt: 120, delivery_fee_inside_dhaka_bdt: nil, delivery_fee_outside_dhaka_bdt: nil
      )
      Plugent::KnowledgeEntry.create!(account_id: shop_a.id, kind: 'delivery', title: 'Hidden draft', body: 'Free',
                                      active: false, private_entry: false)
      Plugent::KnowledgeEntry.create!(account_id: shop_a.id, kind: 'delivery', title: 'Private delivery', body: 'Free',
                                      active: true, private_entry: true)
      Plugent::KnowledgeEntry.create!(account_id: shop_a.id, kind: 'delivery', title: 'Expired offer', body: 'Free',
                                      active: true, private_entry: false, timed_offer: true, expires_at: 1.hour.ago)
      Plugent::KnowledgeEntry.create!(account_id: shop_a.id, kind: 'delivery', title: 'Other only', body: 'Free on Other',
                                      active: true, private_entry: false, catalogue_item: other_a)
    end
    as_restricted_role do
      ctx = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      clear = run_tool('calculate_quote', { 'lines' => [{ 'item_id' => item_a.id, 'quantity' => 2 }], 'location' => 'Sylhet' }, ctx)
      expect(clear[:data]).to include(subtotal_bdt: '3100.00', delivery_fee_bdt: '120.00', total_bdt: '3220.00')
      expect(run_tool('get_delivery_fee', { 'location' => 'Sylhet', 'item_id' => item_a.id }, ctx)[:data]).to include(fee_bdt: '120.00')
      expect(run_tool('get_delivery_fee', { 'location' => 'Sylhet' }, ctx)[:data]).to include(fee_bdt: nil, policy_qualified: true)
    end
  end
  it 'keeps scoped stock alternatives and a full five-line Agentic basket under the byte budget' do
    rows = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      5.times.map do |i|
        item = create_catalog_item("Ceramic planter number #{i}", "GARDEN-#{i}", price_bdt: 660, stock: 12)
        [item, create_variant(item, 'Wide', "wide-#{i}", 740, 4), create_variant(item, 'Tall', "tall-#{i}", 790, 0)]
      end
    end
    publish_fixture(shop_a, owner_a)
    as_restricted_role do
      registry = described_class.default_registry(agentic: true)
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      item, wide, tall = rows.first
      args = { 'item_id' => item.id, 'variant_id' => tall.id }
      result = registry.execute(name: 'get_product_details', arguments: args, context: context, max_result_bytes: 4096)
      expect(result.dig(:data, :item)).to include(status: 'out_of_stock', available_stock: 0)
      expect(result.dig(:data, :item, :in_stock_options).pluck(:id)).to eq([wide.id])
      expect(result.to_json).not_to include('VariantSecretSupplier')
      lines = rows.map { |product, variant, _| { 'item_id' => product.id, 'variant_id' => variant.id, 'quantity' => 2 } }
      quote = registry.execute(name: 'calculate_quote', arguments: { 'lines' => lines }, context: context, max_result_bytes: 4096)
      expect(quote).to include(ok: true)
      expect(quote.dig(:data, :lines).pluck(:line_total_bdt)).to eq(['1480.00'] * 5)
    end
  end

  it 'reports only known rejection codes and redacts invented tool names' do
    event = { type: 'tool_call', tool: 'unknown_tool', error: 'unknown_tool', status: 'rejected' }
    diagnostics = Plugent::Assistant::PreviewDiagnostics
    expect(diagnostics.event(event)).to include(tool: 'unknown_tool', error: 'unknown_tool')
    expect(diagnostics.event(event.merge(tool: 'private-name'))).not_to have_key(:tool)
    expect(diagnostics.event(event.merge(tool: 'get_product_details', error: 'private-name'))).not_to have_key(:error)
  end

  it 'uses whole published option rows in Agentic and keeps the default registry isolated' do
    publish_fixture(shop_a, owner_a)
    tool = described_class.default_registry(agentic: true)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
    pairs = [{ 'field' => 'size', 'value' => 'XL' }, { 'field' => 'color', 'value' => 'black' }]
    args = { 'item_id' => seeded[:variant_l].catalogue_item_id, 'variant_options' => pairs }
    expect(tool.validate('get_product_details', args)).to be_ok
    search = lambda do |filters|
      tool.execute(name: 'search_catalogue', arguments: filters, context: context, max_result_bytes: 4096)
    end
    expect(search.call('variant_options' => [{ 'field' => 'invalid-axis', 'value' => 'black' }])).to include(error: 'unknown_option')
    expect(search.call('variant_options' => []).dig(:data, :filters_applied)).not_to include('variant_options')
    expect(search.call('attributes' => [])).to include(error: 'unknown_attribute')
    expect(registry.validate('get_product_details', args)).not_to be_ok
    result = tool.execute(name: 'get_product_details', arguments: args, context: context, max_result_bytes: 4096)
    expect(result.dig(:data, :item, :variants).pluck(:id)).to eq([seeded[:variant_xl].id])
    expect(result.dig(:data, :item)).not_to have_key(:available_stock)
    pairs.first['value'] = 'XXS'
    miss = tool.execute(name: 'get_product_details', arguments: args, context: context, max_result_bytes: 4096)
    expect(miss.dig(:data, :item)).to include(status: 'no_matching_variant', available_stock: 0, variants: [])
    expect(miss.dig(:data, :item, :in_stock_options).pluck(:id)).to eq([seeded[:variant_l].id])
    expect(result.to_json).not_to include('VariantSecretSupplier')
  end

  it 'keeps partial quote arithmetic and unresolved destinations separate under the restricted role' do
    as_restricted_role do
      tool = described_class.default_registry(agentic: true)
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      lookup = lambda do |location|
        tool.execute(name: 'get_delivery_fee', arguments: { 'location' => location }, context: context, max_result_bytes: 4096)
      end
      expect(lookup.call('Banani DNCC').fetch(:data)).to include(fee_bdt: '60.00', matched_zone: 'inside_dhaka')
      expect(lookup.call('Banani DNCC অথবা চট্টগ্রাম').fetch(:data)).to include(ambiguous: true, fee_bdt: nil)
      expect(lookup.call('Chattogram Heights').fetch(:data)).to include(needs_location: true, fee_bdt: nil)
      first = { 'item_id' => seeded[:panjabi].id, 'variant_id' => seeded[:variant_l].id, 'quantity' => 2 }
      bad = { 'item_id' => seeded[:out_of_stock].id, 'quantity' => 1 }
      quote = lambda do |lines, location|
        tool.execute(name: 'calculate_quote', arguments: { 'lines' => lines, 'location' => location }, context: context, max_result_bytes: 4096)
      end
      partial = quote.call([first, bad], 'চট্টগ্রাম')
      expect(Plugent::Assistant::PreviewDiagnostics.read_status('calculate_quote', partial)).to eq(
        calculation: 'partial', resolved_lines: [first.symbolize_keys]
      )
      expect(partial[:data]).to include(partial_subtotal_bdt: '3800.00')
      expect(partial[:data][:lines].first).to include(item_name: seeded[:panjabi].name, quantity: 2,
                                                     unit_price_bdt: '1900.00', line_total_bdt: '3800.00', variant_label: include('L'))
      expect(partial[:data][:rejected_lines].first).to include(status: 'out_of_stock', available_stock: 0)
      shortage = quote.call([first, first], 'চট্টগ্রাম')
      expect(shortage[:data][:rejected_lines].first).to include(status: 'insufficient_stock', quantity: 4, available_stock: 3)
      wrong = quote.call([first.merge('variant_id' => 999_999)], 'চট্টগ্রাম')
      expect(wrong[:data][:rejected_lines].first).not_to have_key(:variant_id)
      expect(wrong[:data][:rejected_lines].first[:in_stock_options].pluck(:id)).to eq([seeded[:variant_l].id])
      expect(partial.dig(:data, :total_bdt)).to be_nil
      expect(quote.call([first], 'চট্টগ্রাম')[:data]).to include(subtotal_bdt: '3800.00', total_bdt: '3930.00')
      unknown = quote.call([first], 'Unknown place')[:data]
      expect(unknown).to include(subtotal_bdt: '3800.00', total_bdt: nil, needs_zone_choice: true)
      expect(unknown[:conditional_totals_bdt]).to eq('inside_dhaka' => '3860.00', 'outside_dhaka' => '3930.00')
      expect(lookup.call('Unknown place')[:data]).to include(needs_zone_choice: true, matched_zone: nil)
      expect(quote.call([first], 'Banani DNCC অথবা চট্টগ্রাম')[:data]).to include(total_bdt: nil, needs_zone_choice: true)
      expect(quote.call([first], 'চট্টগ্রাম')[:data]).not_to have_key(:conditional_totals_bdt)
    end
  end

  it 'retains a subtotal for an active non-executable offer and restores totals after expiry' do
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::KnowledgeEntry.create!(account_id: shop_a.id, kind: 'policy', title: 'Season benefit',
                                      body: 'সুবিধা পেতে দোকানে জিজ্ঞেস করুন।', active: true, private_entry: false,
                                      timed_offer: true, expires_at: 2.hours.from_now)
    end
    as_restricted_role do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      line = { 'item_id' => seeded[:panjabi].id, 'variant_id' => seeded[:variant_l].id, 'quantity' => 1 }
      args = { 'lines' => [line], 'location' => 'Chattogram' }
      tool = Plugent::Assistant::Tools::AgenticQuote.new
      expect(tool.call(arguments: args, context: context)[:data]).to include(subtotal_bdt: '1900.00', total_bdt: nil, offer_unresolved: true)
      travel 3.hours do
        expect(tool.call(arguments: args, context: context)[:data]).to include(total_bdt: '2030.00', offer_unresolved: false)
      end
    end
  end

  it 'retries an empty category hint only for a substantive search and keeps numeric limits' do
    as_restricted_role do
      ctx = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      agent = described_class.default_registry(agentic: true)
      search = lambda do |args|
        agent.execute(name: 'search_catalogue', arguments: args, context: ctx, max_result_bytes: 4096).fetch(:data)
      end
      args = { 'query' => 'Midnight', 'category' => 'Woven goods', 'in_stock_only' => true }
      expect(run_tool('search_catalogue', args, ctx).dig(:data, :items)).to be_empty
      hit = search.call(args)
      expect(hit[:items].pluck(:id)).to include(seeded[:panjabi].id)
      expect(hit[:filters_relaxed]).to eq(['category'])
      expect(hit[:filters_applied]).to include('in_stock_only')
      expect(search.call(args.merge('max_price_bdt' => 1))[:items]).to be_empty
      expect(search.call(args.except('query'))[:items]).to be_empty
      expect(search.call(args.merge('category' => 'Panjabi'))[:filters_relaxed]).to be_blank
    end
  end


  it 'shows public labels when an Agentic field selection misses, keeping explicit matches selective' do
    as_restricted_role do
      tool = described_class.default_registry(agentic: true)
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      read = lambda do |field|
        args = { 'item_id' => seeded[:panjabi].id, 'fields' => [field] }
        tool.execute(name: 'get_product_details', arguments: args, context: context, max_result_bytes: 4096).dig(:data, :item)
      end
      fallback = read.call('weave')
      expect(fallback).to include(requested_fields_unmatched: true)
      expect(fallback[:custom_fields]).to include('material' => '100% Cotton')
      expect(fallback.to_json).not_to include('internal_notes')
      expect(read.call('material')[:custom_fields].keys).to eq(['material'])
    end
  end


  it 'pages broad matches beyond 200 and sorts the full filtered scope before limiting' do
    seed_bulk_catalogue_items!
    winner = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      create_catalog_item('Bulk Cotton Shirt 206', 'BULK-SHIRT-206', category: 'Shirts', stock: 1,
                          price_bdt: 99, custom_fields: { 'material' => 'Cotton' })
    end
    as_restricted_role do
      ctx = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      agent = described_class.default_registry(agentic: true)
      read = lambda do |args, bytes = 4096|
        expect(agent.validate('search_catalogue', args)).to be_ok
        response = agent.execute(name: 'search_catalogue', arguments: args, context: ctx, max_result_bytes: bytes)
        expect(response[:ok]).to be(true), response.inspect
        response.fetch(:data)
      end
      args = { 'category' => 'Shirts', 'limit' => 10 }
      skus = []
      loop do
        data = read.call(args.merge('offset' => skus.size))
        expect(data).to include(coverage_complete: true, total_matches: 206)
        skus.concat(data[:items].pluck(:sku))
        break unless data[:next_offset]

        expect(data[:next_offset]).to eq(skus.size)
      end
      expect(skus).to eq((1..206).map { |i| "BULK-SHIRT-#{i}" })
      expect(read.call(args.merge('query' => 'Cotton', 'offset' => 200))[:items].pluck(:sku)).to eq(skus.last(6))
      expect(read.call(args.merge('query' => 'BULK-SHIRT-206'))[:items].first[:id]).to eq(winner.id)
      filters = args.merge('sort' => 'price_asc', 'attributes' => [{ 'field' => 'material', 'value' => 'cotton' }])
      expect(read.call(filters)[:items].first[:id]).to eq(winner.id)
      expect(read.call(filters.merge('sort' => 'price_desc'))[:items].first[:sku]).to eq(skus.first)
      short = read.call(args, 800)
      expect(short[:next_offset]).to be_between(1, 9)
      expect(read.call(args.merge('offset' => short[:next_offset]))[:items].first[:sku]).to eq(skus[short[:next_offset]])
      expect(agent.execute(name: 'search_catalogue', arguments: { 'attributes' => [{ 'field' => 'internal_notes', 'value' => 'secret' }] },
                           context: ctx, max_result_bytes: 4096)[:error]).to eq('unknown_attribute')
    end
  end

  it 'compares eligible option prices and continues published policy pages beyond 100' do
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      seed_eligible_ambiguity_fixtures!
      item = create_catalog_item('Travel case', 'CASE', category: 'Gear', stock: 1, price_bdt: 1)
      create_variant(item, 'S', 'case-s', 5, 0)
      create_variant(item, 'L', 'case-l', 95, 2)
      create_catalog_item('Travel pouch', 'POUCH', category: 'Gear', stock: 2, price_bdt: 35)
    end
    as_restricted_role do
      ctx = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      agent = described_class.default_registry(agentic: true)
      search = lambda do |args|
        agent.execute(name: 'search_catalogue', arguments: args, context: ctx, max_result_bytes: 4096).fetch(:data)[:items].pluck(:sku)
      end
      args = { 'category' => 'Gear', 'sort' => 'price_asc' }
      expect(search.call(args)).to eq(%w[CASE POUCH])
      sorted = agent.execute(name: 'search_catalogue', arguments: args.merge('in_stock_only' => true), context: ctx, max_result_bytes: 4096)
      hints = Plugent::Assistant::Agent::ToolProjection.discovery(sorted).dig(:data, :items)
      expect(hints.pluck(:sort_price_bdt)).to eq(%w[35.00 95.00])
      expect(search.call(args.merge('in_stock_only' => true))).to eq(%w[POUCH CASE])
      expect(search.call(args.merge('in_stock_only' => true, 'max_price_bdt' => 40))).to eq(['POUCH'])
      data = agent.execute(name: 'search_shop_knowledge', arguments: { 'query' => 'BulkNoiseTerm', 'offset' => 100 },
                           context: ctx, max_result_bytes: 4096).fetch(:data)
      expect(data[:entries].size).to eq(2)
      expect(data).to include(total_matches: 102, scan_complete: true, coverage_complete: false)
      chunks = lambda do |start|
        args = { 'query' => 'VerboseWarranty', 'body_offset' => start }
        expect(agent.validate('search_shop_knowledge', args)).to be_ok
        agent.execute(name: 'search_shop_knowledge', arguments: args, context: ctx, max_result_bytes: 4096).dig(:data, :entries).first
      end
      first = chunks.call(0)
      expect(first[:body] + chunks.call(first.fetch(:next_body_offset))[:body]).to eq('Warranty clause. ' * 60)
      expect(search.call('attributes' => [{ 'field' => 'unit', 'operator' => 'contains', 'value' => '507' }])).to be_empty
    end
  end


  it 'round trips a published measurement through search and selective reads' do
    field = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      definition = Plugent::ShopFieldRegistry.define!(shop_a, label: 'Dry mass', type: 'integer', unit: 'kg', meaning: 'Empty mass')
      definition.update!(publication: 'published')
      create_catalog_item('Tidal drum', 'DRUM', price_bdt: 41, stock: 2,
                          custom_fields: { definition.storage_key => 27, 'material' => 'Clay', 'supplier_cost' => 'private' })
      definition
    end
    as_restricted_role do
      ctx = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      agent = described_class.default_registry(agentic: true)
      overview = agent.execute(name: 'list_catalogue_overview', arguments: {}, context: ctx, max_result_bytes: 4096)
      expect(overview.dig(:data, :fields)).to include(hash_including(key: field.storage_key, filter_as: 'attributes'))
      sorted = agent.execute(name: 'search_catalogue', arguments: { 'sort' => 'price_asc' }, context: ctx, max_result_bytes: 4096)
      row = Plugent::Assistant::Agent::ToolProjection.discovery(sorted).dig(:data, :items).find { |item| item[:sku] == 'DRUM' }
      expect(row[:attribute_hints]).to include('Dry mass · kg' => 27)
      expect(row).not_to have_key(:custom_fields)
      expect(row.to_json).not_to include('supplier_cost', 'private')
      plain = agent.execute(name: 'search_catalogue', arguments: { 'query' => 'DRUM' }, context: ctx, max_result_bytes: 4096)
      expect(plain.dig(:data, :items).first.keys).not_to include(:sort_price_bdt, :attribute_hints)
      [field.storage_key, 'Dry mass', 'Dry mass · kg'].each do |label|
        filters = { 'attributes' => [{ 'field' => label, 'value' => '27' }] }
        rows = agent.execute(name: 'search_catalogue', arguments: filters, context: ctx, max_result_bytes: 4096)
        expect(rows.dig(:data, :items).pluck(:sku)).to eq(['DRUM'])
        detail = agent.execute(name: 'get_product_details', arguments: { 'sku' => 'DRUM', 'fields' => [label, 'Other'] },
                               context: ctx, max_result_bytes: 4096).dig(:data, :item)
        expect(detail[:custom_fields].keys).to eq([field.storage_key])
        expect(detail[:requested_fields_unmatched]).to be(true)
      end
    end
  end

  it 'returns shop and matching item rules together on a focused Agentic read' do
    notes = seed_slot_and_ambiguity_knowledge!
    as_restricted_role do
      ctx = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      agent = described_class.default_registry(agentic: true)
      lookup = lambda do |scope|
        agent.execute(name: 'search_shop_knowledge', arguments: { 'query' => 'CompetingReturn' }.merge(scope),
                      context: ctx, max_result_bytes: 4096).fetch(:data)
      end
      shop = lookup.call({})
      expect(shop[:scope]).to eq({})
      expect(shop[:entries].pluck(:id)).to eq([notes[:shop_return].id])
      item = lookup.call('item_id' => seeded[:panjabi].id)
      expect(item[:scope]).to eq(item_id: seeded[:panjabi].id)
      expect(item[:entries].pluck(:id)).to contain_exactly(notes[:item_return].id, notes[:shop_return].id)
    end
  end

end
