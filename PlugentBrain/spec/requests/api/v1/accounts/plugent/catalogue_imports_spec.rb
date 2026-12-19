# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'Plugent catalogue imports', type: :request do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:runtime_role) { "plugent_csv_spec_#{Process.pid}" }
  let(:seller_csv) do
    <<~CSV
      Product,Code,Mode,Amount,Units,Fabric,Unused
      পাঞ্জাবি,CSV-01,fixed,১২৫০.৫০,০,Cotton,Ignore this
      Invalid,CSV-02,fixed,unknown,-1,Linen,Ignore this
      Duplicate,csv-01,quote,,,Silk,Ignore this
      Short,CSV-03
    CSV
  end
  let(:seller_mapping) do
    { name: 'Product', sku: 'Code', price_mode: 'Mode', price_bdt: 'Amount', stock: 'Units', material: 'Fabric', skip_6: 'Unused' }
  end

  let!(:shop) { create(:account, name: 'CSV Shop Alpha') }
  let!(:other_shop) { create(:account, name: 'CSV Shop Beta') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:other_owner) { create(:user, account: other_shop, role: :administrator) }
  let!(:same_shop_owner) { create(:user, account: shop, role: :administrator) }
  let!(:staff) { create(:user, account: shop, role: :agent) }

  before do
    Plugent::SetupProfile.create!(account: shop, template_key: 'other', step: 2)
    Plugent::SetupProfile.create!(account: other_shop, template_key: 'other', step: 2)
    admin_connection = Account.connection
    admin_connection.execute("CREATE ROLE #{runtime_role} NOLOGIN NOSUPERUSER NOBYPASSRLS")
    admin_connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{runtime_role}")
    admin_connection.execute("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO #{runtime_role}")
    File.foreach(Rails.root.join('../ops/local/phase1-runtime.sql')) do |line|
      admin_connection.execute(line.gsub('gate1_runtime', runtime_role)) if line.start_with?('GRANT ')
    end
  end

  after do
    Account.connection.execute("DROP OWNED BY #{runtime_role}")
    Account.connection.execute("DROP ROLE #{runtime_role}")
    [Plugent::ImportPreview, Plugent::CatalogueItem, Plugent::ShopField, Plugent::SetupProfile].each do |model|
      model.where(account_id: [shop.id, other_shop.id]).delete_all
    end
    AccountUser.where(account_id: [shop.id, other_shop.id]).delete_all
    [owner, other_owner, same_shop_owner, staff, shop, other_shop].each(&:destroy!)
  end

  def as_runtime
    Account.connection_pool.with_connection do |connection|
      connection.execute("SET ROLE #{runtime_role}")
      yield
    ensure
      connection.execute('RESET ROLE')
    end
  end

  def path(suffix, account = shop)
    "/api/v1/accounts/#{account.id}/plugent/catalogue/import/#{suffix}"
  end

  def upload(csv)
    Rack::Test::UploadedFile.new(StringIO.new(csv), 'text/csv', original_filename: 'fictional-shop.csv')
  end

  def preview(csv = seller_csv, mapping: seller_mapping, actor: owner)
    headers = actor.create_new_auth_token
    params = { file: upload(csv) }
    params[:mapping] = mapping.to_json if mapping
    as_runtime { post path('preview'), params: params, headers: headers }
    response.parsed_body
  end

  def confirm(id, actor: owner, account: shop, **options)
    headers = actor.create_new_auth_token
    as_runtime { post path('confirm', account), params: { preview_id: id, confirmed: true, **options }, headers: headers, as: :json }
    response.parsed_body
  end

  it 'publishes only selected rows and approved dynamic attributes' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Surface finish', type: 'text', meaning: 'Texture')
    field.update!(publication: 'published')
    private_field = Plugent::ShopFieldRegistry.define!(shop, label: 'Internal', type: 'text', meaning: 'Internal')
    csv = "Product Name,SKU,Price,Surface-Finish,Internal\nTray,T1,100,Matte,PrivateValue\nBox,T2,200,Gloss,AnotherValue\n"
    headers = owner.create_new_auth_token
    as_runtime { post path('headers'), params: { file: upload(csv) }, headers: headers }
    mapping = response.parsed_body.dig('data', 'suggestions').invert
    expect(mapping).to include(field.storage_key => 'Surface-Finish', private_field.storage_key => 'Internal')
    staged = preview(csv, mapping: mapping).fetch('data')
    id = staged.fetch('preview_id')
    expect(confirm(id, visible_rows: [999]).dig('error', 'code')).to eq('import_conflict')
    result = confirm(id, visible_rows: [staged.fetch('accepted').first.fetch('row')]).fetch('data')
    expect(Plugent::CatalogueItem.where(id: result['item_ids']).order(:sku).pluck(:status)).to eq(%w[visible hidden])
    publish_fixture(shop, owner)
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      tool = Plugent::Assistant::Tools::GetProductDetails.new
      details = tool.call(arguments: { 'sku' => 'T1' }, context: context)
      expect(details.to_json).to include('Matte')
      expect(details.to_json).not_to include('PrivateValue')
      expect(tool.call(arguments: { 'sku' => 'T2' }, context: context).dig(:data, :found)).to be(false)
    end
  end

  it 'does not publish a withdrawn field when an imported draft becomes visible' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Weave', type: 'text', meaning: 'Weave')
    field.update!(publication: 'published')
    mapping = seller_mapping.except(:material).merge(field.storage_key => 'Fabric')
    id = confirm(preview(mapping: mapping).dig('data', 'preview_id')).dig('data', 'item_ids').sole
    item = Plugent::CatalogueItem.find(id)
    expect(item.custom_fields[field.storage_key]).to eq('Cotton')
    field.update!(publication: 'private')
    params = { revision: item.reload.revision, status: 'visible', publish: true }
    headers = owner.create_new_auth_token
    as_runtime do
      patch "/api/v1/accounts/#{shop.id}/plugent/catalogue/#{id}", params: params, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      draft = Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: { 'sku' => 'CSV-01' }, context: context)
      expect(draft.dig(:data, :found)).to be(false)
    end
    publish_fixture(shop, owner)
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      data = Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: { 'sku' => 'CSV-01' }, context: context)
      expect(data.dig(:data, :found)).to be(true)
      expect(data.to_json).not_to include('Cotton', field.storage_key, 'Ignore this')
    end
    expect(item.reload.custom_fields).not_to have_key(field.storage_key)
    expect(item.owner_fields[field.storage_key]).to eq('Cotton')
  end

  it 'inspects seller headers without staging any data' do
    headers = owner.create_new_auth_token
    expect do
      as_runtime { post path('headers'), params: { file: upload(seller_csv) }, headers: headers }
    end.not_to change(Plugent::ImportPreview, :count)
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('data')).to include(
      'headers' => %w[Product Code Mode Amount Units Fabric Unused],
      'fields' => %w[name sku price_mode price_bdt stock material unit kind category parent_ref variant_price_bdt variant_stock],
      'required_fields' => %w[name price_mode],
      'template_key' => 'other',
      'template_version' => 1
    )
  end

  it 'previews, restores and persists exactly the valid mapped catalogue rows', :aggregate_failures do
    data = nil
    expect { data = preview.fetch('data') }.not_to change(Plugent::CatalogueItem, :count)
    expect(response).to have_http_status(:created)
    expect(data).to include('valid_count' => 1)
    expect(data.fetch('accepted')).to eq(
      [
        { 'row' => 2, 'name' => 'পাঞ্জাবি', 'sku' => 'CSV-01',
          'values' => { 'kind' => 'product', 'name' => 'পাঞ্জাবি', 'sku' => 'CSV-01', 'price_mode' => 'fixed',
                        'price_bdt' => '1250.50', 'stock' => 0, 'custom_fields' => { 'material' => 'Cotton' } } }
      ]
    )
    expect(data.fetch('notes')).to include(
      hash_including('row' => 3, 'field' => 'price_bdt', 'code' => 'invalid_value'),
      hash_including('row' => 3, 'field' => 'stock', 'code' => 'invalid_value'),
      hash_including('row' => 4, 'field' => 'sku', 'code' => 'duplicate_sku'),
      hash_including('row' => 5, 'code' => 'invalid_row')
    )

    headers = owner.create_new_auth_token
    preview_id = data.fetch('preview_id')
    as_runtime { get path("preview/#{preview_id}"), headers: headers, as: :json }
    expect(response.parsed_body.fetch('data')).to include(data)

    result = confirm(preview_id).fetch('data')
    expect(response).to have_http_status(:ok)
    expect(result.fetch('created_count')).to eq(1)
    record = Plugent::CatalogueItem.find(result.fetch('item_ids').sole)
    expect(record).to have_attributes(
      account_id: shop.id, name: 'পাঞ্জাবি', normalized_sku: 'csv-01', price_bdt: BigDecimal('1250.50'),
      stock: 0, custom_fields: { 'material' => 'Cotton' }
    )

    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      found = Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: { 'sku' => 'CSV-01' }, context: context)
      expect(record.status).to eq('hidden')
      expect(found.dig(:data, :found)).to be(false)
      foreign = Plugent::AssistantContext.for_owner_preview(account_id: other_shop.id, actor: other_owner)
      miss = Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: { 'sku' => 'CSV-01' }, context: foreign)
      expect(miss.dig(:data, :found)).to be(false)
    end
    expect { expect(confirm(preview_id).fetch('data')).to eq(result) }.not_to change(Plugent::CatalogueItem, :count)
    travel 7.days + 1.second do
      expect(confirm(preview_id).dig('error', 'code')).to eq('preview_expired')
    end
  end

  it 'keeps staged seller values out of SQL debug logs without losing them on confirmation', :aggregate_failures do
    marker = 'SyntheticSatinQ7319'
    sku = "CSV-#{marker}"
    csv = <<~CSV
      Product,Code,Mode,Amount,Units,Fabric,Unused
      #{marker},#{sku},fixed,1250.50,4,#{marker},unused
      Fictional sample,CSV-02,quote,,,Linen,unused
    CSV
    log = StringIO.new
    logger = ActiveRecord::Base.logger
    ActiveRecord::Base.logger = ActiveSupport::Logger.new(log, level: Logger::DEBUG)

    begin
      data = preview(csv).fetch('data')
    ensure
      ActiveRecord::Base.logger = logger
    end

    expect(log.string).to include(
      'INSERT INTO "plugent"."import_previews"', 'file_digest', '["rows", "[FILTERED]"]', '["accepted", "[FILTERED]"]'
    )
    expect(log.string).to include('["normalized_sku", "[FILTERED]"]')
    expect(log.string).not_to include(marker, marker.downcase)
    staged = Plugent::ImportPreview.find(data.fetch('preview_id'))
    expect(staged.rows.first).to include('name' => marker, 'sku' => sku, 'custom_fields' => { 'material' => marker })
    expect(staged.accepted.first.fetch('values')).to include('name' => marker, 'sku' => sku)
    expect(data.fetch('accepted')).to eq(staged.accepted)

    result = confirm(staged.id).fetch('data')
    expect(response).to have_http_status(:ok)
    expect(Plugent::CatalogueItem.find(result.fetch('item_ids').first)).to have_attributes(
      name: marker, normalized_sku: sku.downcase, price_bdt: BigDecimal('1250.50'), stock: 4, custom_fields: { 'material' => marker }
    )
  end

  it 'keeps seller CSV values out of SQL debug logs during confirmation while preserving safe diagnostics and persistence', :aggregate_failures do
    name_sentinel = 'SyntheticConfirmSilk8412'
    sku_sentinel = 'SKU-ConfirmTag9531'
    price_sentinel = '7391.25'
    stock_sentinel = '4827'
    material_sentinel = 'SyntheticWeave6104'
    csv = <<~CSV
      Product,Code,Mode,Amount,Units,Fabric,Unused
      #{name_sentinel},#{sku_sentinel},fixed,#{price_sentinel},#{stock_sentinel},#{material_sentinel},unused
    CSV
    preview_id = preview(csv).dig('data', 'preview_id')
    expect(response).to have_http_status(:created)

    log = StringIO.new
    logger = ActiveRecord::Base.logger
    ActiveRecord::Base.logger = ActiveSupport::Logger.new(log, level: Logger::DEBUG)

    begin
      result = confirm(preview_id).fetch('data')
    ensure
      ActiveRecord::Base.logger = logger
    end

    expect(response).to have_http_status(:ok)
    expect(log.string).to include('SELECT "plugent"."import_previews".*', 'UPDATE "plugent"."import_previews"')
    expect(log.string).not_to include(
      name_sentinel, name_sentinel.downcase,
      sku_sentinel, sku_sentinel.downcase,
      price_sentinel, stock_sentinel,
      material_sentinel, material_sentinel.downcase
    )

    expect(result).to include('preview_id' => preview_id, 'created_count' => 1)
    created_id = result.fetch('item_ids').sole
    expect(Plugent::CatalogueItem.find(created_id)).to have_attributes(
      account_id: shop.id,
      name: name_sentinel,
      sku: sku_sentinel,
      normalized_sku: sku_sentinel.downcase,
      price_bdt: BigDecimal(price_sentinel),
      stock: stock_sentinel.to_i,
      custom_fields: { 'material' => material_sentinel }
    )

    expect { expect(confirm(preview_id).fetch('data')).to eq(result) }.not_to change(Plugent::CatalogueItem, :count)
  end

  it 'keeps legacy template download, preview and confirmation compatible' do
    headers = owner.create_new_auth_token
    as_runtime { get path('template'), headers: headers }
    expect(response).to have_http_status(:ok)
    expect(response.body).to eq("\uFEFFname,sku,price_mode,price_bdt,stock,image_reference,material,unit\r\n")
    csv = "\uFEFFname,sku,price_mode,price_bdt,stock,image_reference,material,unit\r\nLegacy,LEG-01,quote,,,,Silk,\r\n"
    data = preview(csv, mapping: nil).fetch('data')
    expect(data.fetch('accepted')).to contain_exactly(hash_including('row' => 2, 'name' => 'Legacy', 'sku' => 'LEG-01'))
    result = confirm(data.fetch('preview_id')).fetch('data')
    expect(Plugent::CatalogueItem.find(result.fetch('item_ids').sole)).to have_attributes(name: 'Legacy', price_mode: 'quote', price_bdt: nil)
  end

  it 'returns deterministic validation errors for bad mappings, headings and file bounds' do
    [
      [seller_csv, seller_mapping.except(:name), 'invalid_csv_mapping'],
      [seller_csv, seller_mapping.merge(category: 'Unused'), 'invalid_csv_mapping'],
      [seller_csv, seller_mapping.merge(image_reference: 'Unused'), 'invalid_csv_mapping'],
      [seller_csv, seller_mapping.merge(name: 'Missing'), 'invalid_csv_mapping'],
      [seller_csv, seller_mapping.merge(name: 'Code'), 'invalid_csv_mapping'],
      [seller_csv.sub('Product,Code', 'Product, product '), seller_mapping, 'invalid_csv_mapping_headers'],
      [seller_csv.sub('Product,Code', 'Product,'), seller_mapping, 'invalid_csv_mapping_headers'],
      ['"unterminated', seller_mapping, 'invalid_csv'],
      ['', seller_mapping, 'invalid_csv_mapping_headers'],
      [seller_csv + ("Test,Extra,quote,,,,\n" * 500), seller_mapping, 'csv_limit'],
      ['A' * (1.megabyte + 1), seller_mapping, 'csv_limit']
    ].each do |csv, mapping, code|
      expect(preview(csv, mapping: mapping).dig('error', 'code')).to eq(code)
    end
    expect(Plugent::ImportPreview.where(account: shop)).to be_empty
  end

  it 'rejects confirm-time changes to the mapped rows' do
    id = preview.dig('data', 'preview_id')
    headers = owner.create_new_auth_token
    as_runtime do
      post path('confirm'), params: { preview_id: id, confirmed: true, rows: [{ name: 'Different' }] }, headers: headers, as: :json
    end
    expect(response).to have_http_status(:unprocessable_content)
    expect(Plugent::CatalogueItem.where(account: shop)).to be_empty
    expect(confirm(id).dig('data', 'created_count')).to eq(1)
  end

  it 'rejects oversized headings and values before staging them' do
    headings = (1..101).map { |i| "Column #{i}" }.join(',')
    expect(preview("#{headings}\n").dig('error', 'code')).to eq('invalid_csv_mapping_headers')
    expect(preview("#{seller_csv.lines.first}Long,LONG,quote,,#{'x' * 2_049},,\n").dig('error', 'code')).to eq('invalid_csv')
  end

  it 'requires the initiating owner for restore and confirmation' do
    id = preview.dig('data', 'preview_id')
    [[other_owner, other_shop, :not_found], [same_shop_owner, shop, :not_found], [staff, shop, :forbidden]].each do |actor, account, status|
      headers = actor.create_new_auth_token
      as_runtime { get path("preview/#{id}", account), headers: headers, as: :json }
      expect(response).to have_http_status(status)
      confirm(id, actor: actor, account: account)
      expect(response).to have_http_status(status)
    end
    expect(Plugent::CatalogueItem.where(account: shop)).to be_empty
  end

  it 'rejects an expired preview and detects template drift before writing' do
    id = preview.dig('data', 'preview_id')
    travel 31.minutes do
      expect(confirm(id).dig('error', 'code')).to eq('preview_expired')
      expect(response).to have_http_status(:gone)
    end
    Plugent::SetupProfile.find_by!(account: shop).update!(template_key: 'fashion')
    expect(confirm(id).dig('error', 'code')).to eq('import_conflict')
    expect(response).to have_http_status(:conflict)
    expect(Plugent::CatalogueItem.where(account: shop)).to be_empty
  end

  it 'rolls back the batch on a late SKU conflict introduced on a separate connection' do
    csv = "Product,Code,Mode,Amount,Units,Fabric,Unused\nFirst,FIRST,quote,,,,\nSecond,SECOND,quote,,,,\n"
    id = preview(csv).dig('data', 'preview_id')
    Thread.new do
      as_runtime do
        Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do |account|
          Plugent::CatalogueItem.create!(account: account, name: 'Existing', kind: 'product', sku: 'second', price_mode: 'quote')
        end
      end
    end.value
    expect(confirm(id).dig('error', 'code')).to eq('import_conflict')
    expect(Plugent::CatalogueItem.where(account: shop).pluck(:name)).to eq(['Existing'])
    expect(Plugent::ImportPreview.find(id).result).to be_nil
  end

  it 'replays exactly one result for simultaneous confirmations on separate connections' do
    id = preview.dig('data', 'preview_id')
    expect(id).to be_present
    barrier = Concurrent::CyclicBarrier.new(2)
    threads = Array.new(2) do
      Thread.new do
        as_runtime do
          barrier.wait(5)
          Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do |account|
            Plugent::CatalogueImport.new(account, owner).confirm(id)
          end
        end
      end
    end
    results = threads.map(&:value)
    expect(results.first).to eq(results.last)
    expect(Plugent::CatalogueItem.where(account: shop).pluck(:id)).to eq(results.first.fetch('item_ids'))
    expect(results.first.fetch('created_count')).to eq(1)
  end
end
