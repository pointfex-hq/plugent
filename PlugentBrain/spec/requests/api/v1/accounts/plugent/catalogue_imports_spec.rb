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
    [Plugent::ImportPreview, Plugent::CatalogueVariant, Plugent::CatalogueItem, Plugent::ShopField, Plugent::SetupProfile].each do |model|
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

  def preview(csv = seller_csv, mapping: seller_mapping, actor: owner, **options)
    headers = actor.create_new_auth_token
    params = { file: upload(csv), **options }
    params[:mapping] = mapping.to_json if mapping
    as_runtime { post path('preview'), params: params, headers: headers }
    response.parsed_body
  end

  def confirm(id, actor: owner, account: shop, **options)
    headers = actor.create_new_auth_token
    as_runtime { post path('confirm', account), params: { preview_id: id, confirmed: true, **options }, headers: headers, as: :json }
    response.parsed_body
  end

  def exercise_agentic_reads(context)
    contract = Plugent::Assistant::ProviderContract
    provider = double('offline provider', configured?: true, supports_tools?: true, model: 'offline')
    requests = []
    calls = [['search_catalogue', { 'query' => 'LuminousBasalt' }],
             ['get_product_details', { 'sku' => 'ROCK', 'fields' => ['Measure 81'] }]]
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      requests << request
      name, args = calls.shift
      call = contract::ToolCall.new(id: name, name: name, arguments: args, raw_arguments: args.to_json, malformed: false) if name
      contract::Response.new(content: ('LuminousBasalt' unless name), tool_calls: [call].compact,
                             finish_reason: name ? 'tool_calls' : 'stop', provider: 'offline', model: 'offline', model_version: 'offline',
                             usage: { input_tokens: 40, output_tokens: 10 }, telemetry: { http_status: 200 })
    end
    result = Plugent::Assistant::Agent::Orchestrator.new(
      provider: provider, tools: Plugent::Assistant::Tools::BusinessTools.default_registry(agentic: true),
      budget: instance_double(Plugent::Assistant::ReplyBudget, reserve: nil), reply_mode: 'agentic'
    ).call(context: context, message: 'Which rock has LuminousBasalt?')
    expect(result).to include(reason_code: 'agentic_model_text', sources: [], observed: {})
    expect(JSON.parse(requests[1].messages.last.content).dig('data', 'items').pluck('sku')).to eq(['ROCK'])
    expect(JSON.parse(requests[2].messages.last.content).dig('data', 'item', 'custom_fields').values).to eq(['LuminousBasalt'])
    expect(requests.flat_map(&:messages).map(&:content).join).not_to include('ConfidentialQuartz')
  end

  it 'publishes a wide CSV and discovers a late field without exposing private values' do
    Plugent::CatalogueItem.insert_all!(301.times.map do |i|
      { account_id: shop.id, kind: 'product', name: "Stone #{i}", price_mode: 'quote', status: 'visible' }
    end)
    fields = 82.times.map do |n|
      field = Plugent::ShopFieldRegistry.define!(shop, label: "Measure #{n}", type: 'text', meaning: 'Detail')
      field.update!(publication: n.zero? ? 'private' : 'published')
      field
    end
    mapping = { 'name' => 'Name', 'sku' => 'SKU', 'price_bdt' => 'Price' }.merge(fields.to_h { |f| [f.storage_key, f.definition['label']] })
    values = ['ConfidentialQuartz', *Array.new(80, 'বিবরণ' * 8), 'LuminousBasalt']
    csv = CSV.generate_line(mapping.values) + CSV.generate_line(['Slate', 'ROCK', '1250', *values])
    staged = preview(csv, mapping: mapping).fetch('data')
    expect(staged['valid_count']).to eq(1)
    confirm(staged['preview_id'], visible_rows: [2])
    item = Plugent::CatalogueItem.find_by!(account_id: shop.id, sku: 'ROCK')
    item.update!(description: 'অতিরিক্ত তথ্য ' * 220)
    expect(response).to have_http_status(:ok)
    publish_fixture(shop, owner)
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      details = Plugent::Assistant::Tools::GetProductDetails.new
      exercise_agentic_reads(context)
      first = details.call(arguments: { 'sku' => 'ROCK' }, context: context)
      expect(first.to_json.bytesize).to be <= 3200
      expect(first.dig(:data, :item, :fields_complete)).to be(false)
      cursor = first.dig(:data, :item, :next_cursor)
      values_seen = first.dig(:data, :item, :custom_fields).dup
      description = first.dig(:data, :item, :description).dup
      30.times do
        break unless cursor

        more = details.call(arguments: { 'sku' => 'ROCK', 'cursor' => cursor }, context: context)
        expect(more.to_json.bytesize).to be <= 3200
        page = more.fetch(:data).fetch(:item)
        values_seen.merge!(page[:custom_fields])
        description << page[:description]
        cursor = page[:next_cursor]
      end
      expect(cursor).to be_nil
      expect(values_seen.size).to eq(81)
      expect(description).to eq(item.description)
      last = details.call(arguments: { 'sku' => 'ROCK', 'fields' => [fields.last.storage_key, fields.first.storage_key] }, context: context)
      expect(last.dig(:data, :item, :custom_fields)).to eq(fields.last.storage_key => 'LuminousBasalt')
      search = ->(q) { Plugent::Assistant::Tools::SearchCatalogue.new.call(arguments: { 'query' => q }, context: context).dig(:data, :items) }
      expect(search.call('LuminousBasalt').pluck(:sku)).to eq(['ROCK'])
      expect(search.call('ConfidentialQuartz')).to be_empty
      agent = Plugent::Assistant::Tools::AgenticSearch.new
      lookup = lambda do |label, operator|
        args = { 'attributes' => [{ 'field' => label, 'operator' => operator, 'value' => 'basalt' }] }
        agent.call(arguments: args, context: context)
      end
      expect(lookup.call('Measure 81', 'contains').dig(:data, :items).pluck(:sku)).to eq(['ROCK'])
      expect(lookup.call('Measure 81', 'excludes').dig(:data, :items)).to be_empty
      expect(lookup.call(fields.first.storage_key, 'contains')[:error]).to eq('unknown_attribute')
      expect(search.call('LuminousBaslt').pluck(:sku)).to include('ROCK')
      expect(details.call(arguments: { 'sku' => 'ROCK', 'cursor' => 'unknown' }, context: context)).to include(error: 'stale_cursor')
    end
    item.update!(name: 'Draft slate', revision: item.revision + 1)
    headers = owner.create_new_auth_token
    endpoint = "/api/v1/accounts/#{shop.id}/plugent/catalogue"
    as_runtime do
      get endpoint, params: { workspace: true }, headers: headers
      expect(response.parsed_body.fetch('meta')).to include('pending' => true, 'private_count' => 1)
      get endpoint, params: { workspace: true, cursor: item.id - 1 }, headers: headers
      expect(response.parsed_body.fetch('data').sole.fetch('name')).to eq('Draft slate')
      expect(response.body).not_to include('ConfidentialQuartz')
      get "#{endpoint}/#{item.id}", params: { workspace: true }, headers: headers
      snapshot = response.parsed_body.dig('data', 'published')
      expect(snapshot.fetch('name')).to eq('Slate')
      expect(snapshot.to_json).to include('LuminousBasalt')
      expect(snapshot.to_json).not_to include('ConfidentialQuartz')
    end
  end

  it 'binds selected SKU updates to current revisions and preserves blank stock' do
    item = Plugent::CatalogueItem.create!(account: shop, kind: 'product', status: 'visible', sku: 'R2', name: 'Reed', price_mode: 'fixed', price_bdt: 90, stock: 8)
    upload_update = lambda do
      preview("SKU,Price,Stock\nr2,\"৳১,২০০\", \n", mapping: { sku: 'SKU', price_bdt: 'Price', stock: 'Stock' }, update_existing: 'true').fetch('data')
    end
    stale = upload_update.call
    expect(stale['valid_count']).to eq(1)
    item.update!(stock: 7, revision: item.revision + 1)
    confirm(stale['preview_id'], update_rows: [2])
    expect(response).to have_http_status(:conflict)
    current = upload_update.call
    expect(confirm(current['preview_id'], update_rows: [2]).dig('data', 'updated_count')).to eq(1)
    expect(item.reload).to have_attributes(name: 'Reed', price_bdt: 1200, stock: 7, status: 'visible')
    expect(upload_update.call['valid_count']).to eq(0)
  end

  it 'keeps identical spreadsheets isolated and renames a public label without changing its value' do
    csv = "Name,SKU,Price,Curing,Source\nClay,C-21,125,PorcelainStone,HiddenOrigin\n"
    field = nil
    [[shop, owner], [other_shop, other_owner]].each do |account, actor|
      endpoint = "/api/v1/accounts/#{account.id}/plugent/shop_fields"
      headers = actor.create_new_auth_token
      columns = [{ label: 'Curing', public: account == shop }, { label: 'Source' }]
      as_runtime { post endpoint, params: { columns: columns }, headers: headers, as: :json }
      expect(response).to have_http_status(:created)
      created = response.parsed_body.fetch('data')
      expect(created.last['publication']).to eq('private')
      field = Plugent::ShopField.find(created.first['id']) if account == shop
      mapping = { name: 'Name', price_bdt: 'Price', sku: 'SKU' }
      created.each { |row| mapping[row['storage_key']] = row.dig('definition', 'label') }
      headers = actor.create_new_auth_token
      as_runtime { post path('preview', account), params: { file: upload(csv), mapping: mapping.to_json }, headers: headers }
      confirm(response.parsed_body.dig('data', 'preview_id'), account: account, actor: actor, visible_rows: [2])
      expect(response).to have_http_status(:ok)
    end
    publish_fixture(shop, owner)
    read = lambda do |account, actor|
      as_runtime do
        context = Plugent::AssistantContext.for_owner_preview(account_id: account.id, actor: actor)
        Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: { 'sku' => 'C-21' }, context: context).dig(:data, :item)
      end
    end
    expect(read.call(other_shop, other_owner)).to be_nil
    expect(read.call(shop, owner).to_json).not_to include('HiddenOrigin')
    headers = owner.create_new_auth_token
    as_runtime do
      patch "/api/v1/accounts/#{shop.id}/plugent/shop_fields/#{field.id}",
            params: { revision: field.revision, definition: field.definition.merge('label' => 'Firing') }, headers: headers, as: :json
    end
    expect(response).to have_http_status(:ok)
    publish_fixture(shop, owner)
    data = read.call(shop, owner)
    expect(data[:custom_fields]).to eq(field.storage_key => 'PorcelainStone')
    expect(data[:field_labels]).to eq(field.storage_key => 'Firing')
    publish_fixture(other_shop, other_owner)
    expect(read.call(other_shop, other_owner)[:custom_fields]).to be_empty
  end

  it 'updates exact option combinations without replacing variant identities or omitted siblings' do
    axis = Plugent::ShopFieldRegistry.define!(shop, label: 'Length', kind: 'axis', meaning: 'Duration', type: 'text', uses: %w[display filter])
    axis.update!(publication: 'published')
    mapping = { 'name' => 'Name', 'sku' => 'SKU', 'price_bdt' => 'Price', 'parent_ref' => 'Group',
                'variant_stock' => 'Units', axis.storage_key => 'Length' }
    header = CSV.generate_line(mapping.values)
    csv = header + "Visit,V1,250,p,3,Short\nVisit,V1,250,p,5,Long\n"
    id = preview(csv, mapping: mapping).dig('data', 'preview_id')
    confirm(id, visible_rows: [2])
    variants = Plugent::CatalogueVariant.where(account_id: shop.id).order(:id)
    ids = variants.pluck(:id)
    expect(ids.length).to eq(2)
    publish_fixture(shop, owner)
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      reader = Plugent::Assistant::Tools::AgenticDetails.new
      args = { 'sku' => 'V1', 'variant_options' => [{ 'field' => 'Length', 'value' => 'Long' }] }
      search = Plugent::Assistant::Tools::AgenticSearch.new
      filters = args.except('sku').merge('query' => 'Visit', 'category' => 'Unpublished category')
      expect(search.call(arguments: filters, context: context).dig(:data, :items).pluck(:sku)).to eq(['V1'])
      wrong = filters.merge('variant_options' => [{ 'field' => 'Length', 'value' => 'Unavailable' }])
      expect(search.call(arguments: wrong, context: context).dig(:data, :items)).to be_empty
      expect(reader.call(arguments: args, context: context).dig(:data, :item, :variants).pluck(:id)).to eq([ids.last])
      expect(reader.call(arguments: args.merge('variant_id' => ids.first), context: context).dig(:data, :item, :variants)).to be_empty
    end
    update = preview(header + "Visit,V1,250,p,0,Short\n", mapping: mapping, update_existing: 'true').fetch('data')
    expect(confirm(update['preview_id'], update_rows: [2]).dig('data', 'updated_count')).to eq(1)
    expect(variants.reload.pluck(:id, :stock)).to eq(ids.zip([0, 5]))
  end

  it 'only creates selected rows, rejects a forged update and preserves owner visibility on replay' do
    staged = preview("Name,SKU,Price\nDesk,A1,10\nLamp,A2,12\n", mapping: { name: 'Name', sku: 'SKU', price_bdt: 'Price' }).fetch('data')
    id = staged.fetch('preview_id')
    confirm(id, update_rows: [2])
    expect(response).to have_http_status(:conflict)
    confirm(id, create_rows: [3], visible_rows: [2])
    expect(response).to have_http_status(:conflict)
    expect(confirm(id, create_rows: [3]).dig('data', 'created_count')).to eq(1)
    confirm(id, visible_rows: [2, 3])
    expect(Plugent::CatalogueItem.where(account_id: shop.id).pluck(:sku, :status)).to eq([['A2', 'hidden']])
  end

  it 'rejects malformed bulk approval, duplicate labels and unauthorized requests without partial writes' do
    endpoint = "/api/v1/accounts/#{shop.id}/plugent/shop_fields"
    submit = lambda do |actor, columns|
      headers = actor.create_new_auth_token
      as_runtime { post endpoint, params: { columns: columns }, headers: headers, as: :json }
    end
    submit.call(owner, [{ label: 'Origin' }, { label: 'origin' }])
    expect(response).to have_http_status(:unprocessable_entity)
    submit.call(owner, [{ label: 'Source', public: 'false' }])
    expect(response).to have_http_status(:unprocessable_entity)
    submit.call(staff, [{ label: 'Grade' }])
    expect(response).to have_http_status(:forbidden)
    expect(Plugent::ShopField.where(account_id: shop.id)).to be_empty
  end

  it 'requires republishing a reviewed field update and rejects continuation across revisions' do
    field = Plugent::ShopFieldRegistry.define!(shop, label: 'Technique', type: 'text', meaning: 'Process')
    field.update!(publication: 'published')
    mapping = { 'sku' => 'SKU', field.storage_key => 'Technique' }
    item = Plugent::CatalogueItem.create!(account: shop, name: 'Vase', kind: 'product', sku: 'V8', status: 'visible',
                                          description: 'Long description ' * 130, price_mode: 'quote',
                                          custom_fields: { field.storage_key => 'Cast' })
    publish_fixture(shop, owner)
    read = lambda do |extra = {}|
      as_runtime do
        context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
        Plugent::Assistant::Tools::GetProductDetails.new.call(arguments: { 'item_id' => item.id }.merge(extra), context: context)
      end
    end
    before = read.call.dig(:data, :item)
    cursor = before.fetch(:next_cursor)
    staged = preview("SKU,Technique\nV8,Thrown\n", mapping: mapping, update_existing: 'true').fetch('data')
    expect(confirm(staged['preview_id'], update_rows: [2]).dig('data', 'updated_count')).to eq(1)
    expect(read.call.dig(:data, :item, :custom_fields)).to eq(field.storage_key => 'Cast')
    publish_fixture(shop, owner)
    expect(read.call.dig(:data, :item, :custom_fields)).to eq(field.storage_key => 'Thrown')
    expect(read.call('cursor' => cursor)).to include(error: 'stale_cursor')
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
