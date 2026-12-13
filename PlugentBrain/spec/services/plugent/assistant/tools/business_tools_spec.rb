# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Tools::BusinessTools, type: :model do
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { 'plugent_p21_tools_rls_test_role' }
  let(:runtime_sql_path) { Rails.root.join('../plan/gate-1/phase1-runtime.sql') }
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
        [Plugent::CatalogueVariant, Plugent::CatalogueItem, Plugent::KnowledgeEntry, Plugent::BusinessSetting].each do |model|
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
end
