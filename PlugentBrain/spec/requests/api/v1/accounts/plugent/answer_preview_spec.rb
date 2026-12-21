# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Plugent answer preview', type: :request do
  self.use_transactional_tests = false

  let!(:shop) { create(:account, name: 'Preview Shop Alpha') }
  let!(:other_shop) { create(:account, name: 'Preview Shop Beta') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:other_owner) { create(:user, account: other_shop, role: :administrator) }
  let!(:staff) { create(:user, account: shop, role: :agent) }
  let(:runtime_role) { "plugent_answer_preview_#{Process.pid}" }

  before do
    connection = Account.connection
    connection.execute("CREATE ROLE #{runtime_role} NOLOGIN NOSUPERUSER NOBYPASSRLS")
    connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{runtime_role}")
    connection.execute("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO #{runtime_role}")
    File.foreach(Rails.root.join('../ops/local/phase1-runtime.sql')) do |line|
      connection.execute(line.gsub('gate1_runtime', runtime_role)) if line.start_with?('GRANT ')
    end
  end

  after do
    Account.connection.execute("DROP OWNED BY #{runtime_role}")
    Account.connection.execute("DROP ROLE #{runtime_role}")
    [Plugent::KnowledgeGap, Plugent::KnowledgeEntry, Plugent::CatalogueVariant, Plugent::ItemFieldValue,
     Plugent::CatalogueItem, Plugent::BusinessSetting, Plugent::PublicationVersion].each do |model|
      model.where(account_id: [shop.id, other_shop.id]).delete_all
    end
    AccountUser.where(account_id: [shop.id, other_shop.id]).delete_all
    [owner, other_owner, staff, shop, other_shop].each(&:destroy!)
  end

  def path(account = shop)
    "/api/v1/accounts/#{account.id}/plugent/answer_preview"
  end

  def get_preview(account = shop, actor = owner, params = {})
    as_runtime do
      get path(account), params: params, headers: actor.create_new_auth_token
    end
    response.parsed_body['data']
  end

  def as_runtime
    Account.connection_pool.with_connection do |connection|
      connection.execute("SET ROLE #{runtime_role}")
      yield
    ensure
      connection.execute('RESET ROLE')
    end
  end

  def submit(account, actor, token)
    as_runtime do
      post path(account), params: { review: token }, headers: actor.create_new_auth_token, as: :json
    end
  end

  def publish(account = shop, actor = owner)
    submit(account, actor, get_preview(account, actor).dig('owner', 'review'))
    expect(response).to have_http_status(:accepted)
    expect(Account.connection.select_value('SELECT plugent.consume_publication()')).to be(true)
  end

  it 'rejects stale approvals on both sides of the queue and denies runtime promotion' do
    item = Plugent::CatalogueItem.create!(account: shop, name: 'Fan', kind: 'product',
                                         status: 'visible', price_mode: 'fixed', price_bdt: 100)
    token = get_preview.dig('owner', 'review')
    item.update!(price_bdt: 200)
    submit(shop, owner, token)
    expect(response).to have_http_status(:conflict)
    submit(shop, owner, get_preview.dig('owner', 'review'))
    expect(response).to have_http_status(:accepted)
    item.update!(price_bdt: 300)
    expect(Account.connection.select_value('SELECT plugent.consume_publication()')).to be(false)
    expect(get_preview.dig('published', 'items')).to be_empty
    as_runtime do
      %w[publication_versions live_catalogue_items].each do |name|
        expect(Account.connection.select_value("SELECT has_table_privilege('plugent.#{name}', 'UPDATE')")).to be(false)
      end
      expect { Account.connection.execute('SELECT plugent.consume_publication()') }.to raise_error(ActiveRecord::StatementInvalid)
    end
    publish
    before = get_preview.fetch('publication_version')
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      deps = [{ kind: 'publication_version', version: before }]
      checker = Plugent::Assistant::Agent::EvidenceRechecker.new
      accepted = checker.admit(context: context, sources: [], dependencies: deps) do
        # A second connection cannot make a price change durable between
        # admission and the conversation memory commit.
        blocked = Thread.new do
          Account.connection_pool.with_connection do |db|
            db.transaction do
              db.execute("SET LOCAL lock_timeout = '250ms'")
              db.execute("UPDATE plugent.catalogue_items SET price_bdt = 301 WHERE id = #{item.id}")
            end
            false
          rescue ActiveRecord::LockWaitTimeout
            true
          end
        end.value
        expect(blocked).to be(true)
      end
      expect(accepted).to be(true)
    end
    item.update!(price_bdt: 350)
    expect(get_preview.dig('published', 'items').sole['price_bdt']).to eq('300.00')
    expect(get_preview.dig('owner', 'draft', 'items').sole['price_bdt']).to eq('350.00')
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      actual = context.with_read_access { |a| Plugent::Facts.source::CatalogueItem.visible_to_assistant(a.id).sole.price_bdt.to_i }
      expect(actual).to eq(300)
    end
    publish
    expect(get_preview.dig('published', 'items').sole['price_bdt']).to eq('350.00')
    item.update!(price_mode: 'quote', price_bdt: nil)
    expect(get_preview.dig('published', 'items').sole['price_bdt']).to be_nil
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      deps = [{ kind: 'publication_version', version: before }]
      checker = Plugent::Assistant::Agent::EvidenceRechecker.new
      expect(checker.admit(context: context, sources: [], dependencies: deps) { raise 'stale memory commit' }).to be(false)
      expect(Plugent::Assistant::Agent::EvidenceRechecker.new.valid?(context: context, sources: [], dependencies: deps)).to be(false)
    end
  end

  it 'cannot reuse a review across shops, restore withdrawn facts or publish for a former owner' do
    item = Plugent::CatalogueItem.create!(account: shop, name: 'Cotton', kind: 'product',
                                         status: 'visible', price_mode: 'fixed', price_bdt: 100)
    Plugent::CatalogueItem.create!(account: other_shop, name: 'Cotton', kind: 'product',
                                  status: 'visible', price_mode: 'fixed', price_bdt: 200)
    token = get_preview.dig('owner', 'review')
    submit(other_shop, other_owner, token)
    expect(response).to have_http_status(:conflict)
    submit(shop, staff, token)
    expect(response).to have_http_status(:forbidden)
    publish
    item.update!(price_bdt: 102)
    old = get_preview.dig('owner', 'review')
    item.update!(status: 'hidden')
    item.update!(status: 'visible')
    submit(shop, owner, old)
    expect(response).to have_http_status(:conflict)
    expect(get_preview.dig('published', 'items')).to be_empty
    publish
    expect(get_preview.dig('published', 'items').sole['price_bdt']).to eq('102.00')
    submit(other_shop, other_owner, get_preview(other_shop, other_owner).dig('owner', 'review'))
    expect(response).to have_http_status(:accepted)
    other_owner.account_users.find_by!(account: other_shop).update_column(:role, 0)
    expect(Account.connection.select_value('SELECT plugent.consume_publication()')).to be(false)
    expect(Plugent::Facts::Published::CatalogueItem.where(account_id: other_shop.id)).to be_empty
  end

  it 'requires the complete reviewed catalogue and rejects a stale or foreign next page' do
    items = 51.times.map do |number|
      Plugent::CatalogueItem.create!(account: shop, name: "Lamp #{number}", kind: 'product',
                                     status: 'visible', price_mode: 'fixed', price_bdt: 100 + number)
    end
    first = get_preview.fetch('owner')
    expect(first.dig('draft', 'items').size).to eq(50)
    expect(first['review']).to be_nil
    cursor = first.fetch('continuation')
    get_preview(other_shop, other_owner, continuation: cursor)
    expect(response).to have_http_status(:conflict)
    items.first.update!(price_bdt: 400)
    get_preview(shop, owner, continuation: cursor)
    expect(response).to have_http_status(:conflict)
    cursor = get_preview.dig('owner', 'continuation')
    last = get_preview(shop, owner, continuation: cursor).fetch('owner')
    expect(last.dig('draft', 'items').sole['name']).to eq('Lamp 50')
    submit(shop, owner, last.fetch('review'))
    expect(response).to have_http_status(:accepted)
    expect(Account.connection.select_value('SELECT plugent.consume_publication()')).to be(true)
    expect(Plugent::Facts::Published::CatalogueItem.where(account_id: shop.id).count).to eq(51)
  end

  it 'reviews future and option-specific facts without exposing future text as a current answer' do
    item = Plugent::CatalogueItem.create!(account: shop, name: 'Tee', kind: 'product', status: 'visible', price_mode: 'quote')
    variant = Plugent::CatalogueVariant.create!(account: shop, catalogue_item: item, options: { 'size' => 'XL' })
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'XL care', body: 'Cold wash', active: true,
                                    catalogue_item: item, variant_id: variant.id, variant_revision: variant.revision)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Summer', body: 'Future hours', active: true,
                                    starts_at: 1.day.from_now, expires_at: 2.days.from_now)
    expect(get_preview.dig('owner', 'details', 'scheduled').sole['body']).to eq('Future hours')
    publish
    facts = get_preview.fetch('published')
    expect(facts.fetch('knowledge')).to contain_exactly(include('variant_id' => variant.id, 'body' => 'Cold wash'))
    expect(facts.to_json).not_to include('Future hours')
    variant.update!(revision: variant.revision + 1, options: { 'size' => 'L' })
    expect(get_preview.dig('published', 'knowledge')).to be_empty
  end

  # One sequence checks publication, privacy withdrawal and tenant authorization together.
  # rubocop:disable RSpec/MultipleExpectations
  it 'tells the owner whether meaning search is on and how many published records wait for indexing' do
    Plugent::CatalogueItem.create!(account: shop, name: 'Lamp', sku: 'MS-1', kind: 'product', status: 'visible',
                                   price_mode: 'fixed', price_bdt: 990, stock: 2)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Returns', body: 'Bring the receipt.', active: true)
    Plugent::CatalogueItem.create!(account: other_shop, name: 'Other lamp', sku: 'MS-2', kind: 'product', status: 'visible',
                                   price_mode: 'fixed', price_bdt: 1250)
    publish
    publish(other_shop, other_owner)

    expect(get_preview.dig('owner', 'meaning_search')).to eq('enabled' => false)
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') do
      expect(get_preview.dig('owner', 'meaning_search')).to eq('enabled' => true, 'waiting_count' => 2)
      encoder = instance_double(Plugent::Assistant::TextEncoder)
      allow(encoder).to receive(:passages) { |texts| texts.map { Array.new(Plugent::Assistant::TextEncoder::DIMENSIONS, 0.1) } }
      as_runtime { Plugent::SearchIndex.new(shop.id, encoder: encoder).run }
      expect(get_preview.dig('owner', 'meaning_search')).to eq('enabled' => true, 'waiting_count' => 0)
      expect(get_preview(other_shop, other_owner).dig('owner', 'meaning_search')).to eq('enabled' => true, 'waiting_count' => 1)
    end
  end

  it 'shows only current published facts and never crosses shops or owner access' do
    visible = Plugent::CatalogueItem.create!(account: shop, name: 'Lamp', sku: 'AB-1', kind: 'product',
                                             status: 'visible', price_mode: 'fixed', price_bdt: 990, stock: 7,
                                             custom_fields: { 'material' => 'Brass', 'internal_cost' => '400' })
    Plugent::CatalogueItem.create!(account: shop, name: 'Secret lamp', kind: 'product', status: 'hidden',
                                   price_mode: 'quote')
    Plugent::CatalogueItem.create!(account: other_shop, name: 'Other lamp', sku: 'AB-1', kind: 'product',
                                   status: 'visible', price_mode: 'fixed', price_bdt: 1250)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Returns', body: 'Bring the receipt.', active: true)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Private number', body: 'Internal 1234.',
                                    active: false, private_entry: true)
    Plugent::KnowledgeEntry.create!(account: shop, kind: 'policy', title: 'Old offer', body: 'Former offer.',
                                    active: true, starts_at: 2.days.ago, expires_at: 1.day.ago, timed_offer: true)
    Plugent::KnowledgeGap.create!(account_id: shop.id, topic: 'warranty')

    publish
    result = get_preview
    expect(response).to have_http_status(:ok)
    expect(result.dig('published', 'items').sole).to include('id' => visible.id, 'price_bdt' => '990.00',
                                                             'stock_state' => 'in_stock')
    expect(result.dig('published', 'knowledge').sole['title']).to eq('Returns')
    expect(result.dig('owner', 'hidden_item_count')).to eq(1)
    expect(result.dig('owner', 'unpublished_knowledge_count')).to eq(1)
    expect(result.dig('owner', 'gaps')).to eq(['warranty'])
    expect(result.to_json).not_to include('internal_cost', '400', 'Secret lamp', 'Internal 1234', 'Other lamp', '1250.00', '"stock":7')

    private_variant = Plugent::CatalogueVariant.create!(account: shop, catalogue_item: visible,
                                                        options: { 'private_shape' => 'Internal large' })
    publish
    expect(get_preview.dig('published', 'items').sole).to include('price_bdt' => nil, 'stock_state' => 'unknown')
    private_variant.destroy!

    visible.update!(price_bdt: 1010, revision: visible.revision + 1)
    expect(get_preview.dig('owner', 'draft', 'items').sole['price_bdt']).to eq('1010.00')
    expect(get_preview.dig('published', 'items').sole['price_bdt']).to be_nil
    publish
    expect(get_preview.dig('published', 'items').sole['price_bdt']).to eq('1010.00')
    visible.update!(status: 'hidden', revision: visible.revision + 1)
    expect(get_preview.dig('published', 'items')).to be_empty

    publish(other_shop, other_owner)
    get_preview(shop, staff)
    expect(response).to have_http_status(:forbidden)
    get_preview(other_shop, owner)
    expect(response).to have_http_status(:not_found)
    expect(get_preview(other_shop, other_owner).dig('published', 'items').sole['price_bdt']).to eq('1250.00')
  end
  # rubocop:enable RSpec/MultipleExpectations

  it 'rejects invalid cursors' do
    get_preview(shop, owner, item_cursor: '-1')
    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'shows only the delivery area whose reviewed fee is missing' do
    setting = Plugent::BusinessSetting.create!(account: shop, delivery_mode: 'zoned', fulfillment_method: 'delivery',
                                               delivery_fee_inside_dhaka_bdt: 0)
    publish
    expect(get_preview.dig('published', 'delivery')).to include(
      'revision' => setting.revision,
      'mode' => 'zoned',
      'fees' => { 'inside_dhaka' => '0.00' }
    )
    expect(get_preview.dig('owner', 'delivery_fee_gaps')).to eq(['outside_dhaka'])
    setting.update!(fulfillment_method: 'pickup')
    expect(get_preview.dig('published', 'delivery')).to be_nil
    expect(get_preview.dig('owner', 'delivery_fee_gaps')).to be_empty
  end

  it 'does not imply generic fees when a published delivery policy applies' do
    Plugent::BusinessSetting.create!(account: shop, delivery_mode: 'flat', fulfillment_method: 'delivery',
                                     delivery_fee_bdt: 70)
    Plugent::KnowledgeEntry.create!(account_id: shop.id, kind: 'delivery', title: 'Free over two XL',
                                    body: 'Delivery is free for two or more XL items.', active: true, private_entry: false)

    publish
    result = get_preview
    expect(result.dig('published', 'delivery')).to be_nil
    expect(result.dig('owner', 'delivery_fee_gaps')).to be_empty
    expect(result.dig('published', 'knowledge').pluck('kind')).to include('delivery')
  end

  it 'bumps the tenant version for restricted runtime writes and exposes only its own version' do
    headers = owner.create_new_auth_token
    as_runtime do
      post "/api/v1/accounts/#{shop.id}/plugent/catalogue",
           params: { kind: 'product', name: 'Hidden test item', price_mode: 'quote', status: 'hidden' },
           headers: headers, as: :json
    end
    expect(response).to have_http_status(:created)
    first_version = get_preview.fetch('publication_version')
    expect(first_version).to be > 0

    as_runtime do
      patch "/api/v1/accounts/#{shop.id}/plugent/settings",
            params: { revision: 0, tone: 'friendly' }, headers: headers, as: :json
    end
    expect(response).to have_http_status(:ok)
    expect(get_preview.fetch('publication_version')).to be > first_version

    other_version = get_preview(other_shop, other_owner).fetch('publication_version')
    expect(other_version).to eq(0)
  end
end
