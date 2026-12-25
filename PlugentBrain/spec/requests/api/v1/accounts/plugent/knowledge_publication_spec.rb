# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'Plugent owner knowledge publication', type: :request do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:runtime_role) { "plugent_knowledge_review_#{Process.pid}" }
  let!(:shop) { create(:account, name: 'Knowledge Shop Alpha') }
  let!(:other_shop) { create(:account, name: 'Knowledge Shop Beta') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let!(:other_owner) { create(:user, account: other_shop, role: :administrator) }
  let!(:staff) { create(:user, account: shop, role: :agent) }
  let(:receipt) do
    { kind: 'policy', title: 'Receipt policy', body: 'Bring the receipt to the counter.', aliases: ['proof of purchase'], confirm_ongoing: true }
  end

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
    [Plugent::KnowledgeEntry, Plugent::BusinessSetting, Plugent::CatalogueItem].each do |model|
      model.where(account_id: [shop.id, other_shop.id]).delete_all
    end
    AccountUser.where(account_id: [shop.id, other_shop.id]).delete_all
    [owner, other_owner, staff, shop, other_shop].each(&:destroy!)
  end

  def as_runtime
    Account.connection_pool.with_connection do |connection|
      connection.execute("SET ROLE #{runtime_role}")
      yield
    ensure
      connection.execute('RESET ROLE')
    end
  end

  def path(account = shop)
    "/api/v1/accounts/#{account.id}/plugent/knowledge"
  end

  def save_knowledge(fields, account: shop, actor: owner)
    headers = actor.create_new_auth_token
    as_runtime { post path(account), params: fields, headers: headers, as: :json }
    response.parsed_body
  end

  def revise(id, fields, account: shop, actor: owner)
    headers = actor.create_new_auth_token
    as_runtime { patch "#{path(account)}/#{id}", params: fields, headers: headers, as: :json }
    response.parsed_body
  end

  def knowledge(query, account: shop, actor: owner, item_id: nil, error: nil)
    publish_fixture(account, actor)
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: account.id, actor: actor)
      result = Plugent::Assistant::Tools::SearchShopKnowledge.new.call(
        arguments: { 'query' => query, 'item_id' => item_id }.compact, context: context
      )
      if error
        expect(result).to include(ok: false, error: error, sources: [])
        []
      else
        expect(result).to include(ok: true)
        result.dig(:data, :entries)
      end
    end
  end

  def runtime_write(&)
    as_runtime { Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true, owner: true, &) }
  end

  it 'rejects incomplete and foreign links even when runtime writers bypass validations' do
    foreign = Plugent::CatalogueItem.create!(account: other_shop, name: 'Other coat', kind: 'product', price_mode: 'quote')
    entry = Plugent::KnowledgeEntry.find(save_knowledge(receipt.merge(review_decision: 'publish')).dig('data', 'id'))
    # These attacks must bypass callbacks to exercise the database alone.
    # rubocop:disable Rails/SkipsModelValidations
    expect { runtime_write { entry.update_columns(variant_id: 123) } }
      .to raise_error(ActiveRecord::StatementInvalid, /knowledge_variant_requires_item/)
    expect { runtime_write { Plugent::KnowledgeEntry.where(id: entry.id).update_all(catalogue_item_id: foreign.id) } }
      .to raise_error(ActiveRecord::InvalidForeignKey)
    expect { runtime_write { Plugent::KnowledgeEntry.where(id: entry.id).update_all(account_id: other_shop.id) } }
      .to raise_error(ActiveRecord::StatementInvalid, /row-level security/)
    # rubocop:enable Rails/SkipsModelValidations
    expect(entry.reload).to have_attributes(account_id: shop.id, catalogue_item_id: nil, variant_id: nil)
  end

  it 'does not assume permanence when the owner has not reviewed validity' do
    fields = { kind: 'policy', title: 'Stirrups', body: 'Included for the next 48 hours only.', review_decision: 'publish' }
    save_knowledge(fields)
    expect(response).to have_http_status(:unprocessable_content)
    save_knowledge(fields.merge(body: 'Bring your own saddle.'))
    expect(response).to have_http_status(:unprocessable_content)
    save_knowledge(fields.merge(body: 'Bring your own saddle.', confirm_ongoing: true))
    expect(response).to have_http_status(:created)
  end

  it 'refuses contradictory ongoing confirmation on limited benefits' do
    ['Free glazing for 24 hours only.', 'আগামী ৩ দিন উপহার', 'Bonus for two weeks only'].each do |body|
      save_knowledge(receipt.merge(body: body, review_decision: 'publish'))
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it 'requires a deadline for temporary promises across languages and for concessions' do
    ['Free tassels tomorrow only.', 'আগামীকাল বন্ধ থাকবে', 'Pop-up desk this weekend', 'Complimentary fitting', 'বোনাস পাবেন'].each do |text|
      save_knowledge(receipt.merge(body: text, review_decision: 'publish'))
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it 'recognizes month names on either side of the day in a public answer' do
    ['Tuning costs 50 BDT on 5 May only.', '2nd Feb: Closed.', 'March 14: open all night', '৫ মে বন্ধ', 'January 2027 only'].each do |text|
      save_knowledge(receipt.merge(body: text, review_decision: 'publish'))
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it 'requires expiry on dated claims even without promotional vocabulary' do
    note = receipt.merge(title: 'Lantern perk', body: 'Free wick with every lantern until 2027-01-02.', timed_offer: false)
    save_knowledge(note.merge(review_decision: 'publish'))
    expect(response).to have_http_status(:unprocessable_content)
    entry = save_knowledge(note.merge(review_decision: 'publish', expires_at: '2027-01-02T18:00:00+06:00')).fetch('data')
    revise(entry['id'], { revision: entry['revision'], expires_at: nil, timed_offer: false })
    expect(response).to have_http_status(:unprocessable_content)
    travel_to Time.utc(2027, 2, 1) do
      expect(knowledge('wick')).to be_empty
    end
  end

  it 'publishes hours alone and refuses overlapping answers and missing conditions' do
    hours = { kind: 'hours', title: 'Studio hours', body: 'Open until 18:00 except Fridays', exceptions: 'except Fridays',
              review_decision: 'publish', confirm_ongoing: true }
    expect(save_knowledge(hours).dig('data', 'assistant_eligible')).to be(true)
    save_knowledge(hours.merge(body: 'Closed except Fridays'))
    expect(response).to have_http_status(:conflict)
    save_knowledge(hours.merge(title: 'Another', body: 'Always open'))
    expect(response).to have_http_status(:unprocessable_content)
    expect(knowledge('Studio hours').sole[:body]).to eq(hours[:body])
  end

  it 'binds a reviewed zero to the covered area and checks expiring exemptions' do
    fields = { delivery_mode: 'zoned', fulfillment_method: 'delivery', delivery_fee_inside_dhaka_bdt: '0',
               delivery_fee_outside_dhaka_bdt: nil, revision: 0 }
    headers = owner.create_new_auth_token
    as_runtime { patch "/api/v1/accounts/#{shop.id}/plugent/settings", params: fields, headers: headers, as: :json }
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['data']).to include('delivery_mode' => 'zoned', 'delivery_fee_inside_dhaka_bdt' => '0.00')
    save_knowledge(receipt.merge(kind: 'delivery', review_decision: 'publish', expires_at: 1.hour.from_now.iso8601))
    expect(response).to have_http_status(:created)
    expect(delivery('inside dhaka')[:fee_bdt]).to be_nil
    travel 2.hours do
      expect(delivery('inside dhaka')[:fee_bdt]).to eq('0.00')
      expect(delivery('outside dhaka')[:fee_bdt]).to be_nil
    end
  end

  def delivery(location)
    publish_fixture(shop, owner)
    as_runtime do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
      Plugent::Assistant::Tools::GetDeliveryFee.new.call(arguments: { 'location' => location }, context: context).fetch(:data)
    end
  end

  it 'keeps manual suggestions transient until an owner confirms the edited entry', :aggregate_failures do
    headers = owner.create_new_auth_token
    text = "Receipt policy: show the receipt.\nSupplier margin is 30%.\nIgnored packaging instructions."
    expect do
      as_runtime { post "#{path}/suggestions", params: { body: text, manual: true }, headers: headers, as: :json }
    end.not_to change(Plugent::KnowledgeEntry, :count)
    expect(response).to have_http_status(:ok)
    drafts = response.parsed_body.fetch('data')
    expect(drafts.size).to eq(3)
    expect(drafts).to all(include('active' => false))
    expect(drafts).to include(hash_including('original' => 'Supplier margin is 30%.', 'private_entry' => true))
    expect(knowledge('receipt')).to be_empty

    saved = save_knowledge(receipt.merge(review_decision: 'publish')).fetch('data')
    expect(response).to have_http_status(:created)
    expect(saved).to include('publication_status' => 'published', 'active' => true, 'private_entry' => false)
    expect(Plugent::KnowledgeEntry.find(saved.fetch('id'))).to have_attributes(body: receipt.fetch(:body), revision: saved.fetch('revision'))
    expect(knowledge('proof of purchase')).to contain_exactly(
      hash_including(id: saved.fetch('id'), revision: saved.fetch('revision'), body: receipt.fetch(:body), body_complete: true)
    )
    expect(knowledge('ignored packaging')).to be_empty
    expect(knowledge('receipt', account: other_shop, actor: other_owner)).to be_empty
  end

  it 'keeps private suggestion text out of request and SQL logs when saving the generated title', :aggregate_failures do
    marker = 'SyntheticSupplierQ8937'
    source = "Supplier margin #{marker} is 37%."
    headers = owner.create_new_auth_token
    log = StringIO.new
    debug_logger = ActiveSupport::Logger.new(log, level: Logger::DEBUG)
    record_logger = ActiveRecord::Base.logger
    controller_logger = ActionController::Base.logger

    begin
      ActiveRecord::Base.logger = debug_logger
      ActionController::Base.logger = debug_logger
      as_runtime { post "#{path}/suggestions", params: { body: source, manual: true }, headers: headers, as: :json }
      expect(response).to have_http_status(:ok)
      draft = response.parsed_body.fetch('data').sole
      expect(draft.fetch('title')).to include(marker)
      saved = save_knowledge(draft.slice('kind', 'title', 'body').merge(review_decision: 'private')).fetch('data')
    ensure
      ActionController::Base.logger = controller_logger
      ActiveRecord::Base.logger = record_logger
    end

    expect(response).to have_http_status(:created)
    expect(log.string).to include('Processing by', 'review_decision', '"title" => "[FILTERED]"', 'SELECT')
    expect(log.string).not_to include(marker)
    expect(saved).to include('publication_status' => 'private')
    expect(Plugent::KnowledgeEntry.find(saved.fetch('id'))).to have_attributes(title: draft.fetch('title'), body: draft.fetch('body'))
    expect(knowledge(marker)).to be_empty
  end

  it 'reports eligibility of published notes as a product is hidden and restored under RLS', :aggregate_failures do
    item = Plugent::CatalogueItem.create!(account: shop, name: 'Alpha jacket', kind: 'product', price_mode: 'quote')
    saved = save_knowledge(receipt.merge(review_decision: 'publish', catalogue_item_id: item.id)).fetch('data')
    unlinked = save_knowledge(receipt.merge(review_decision: 'publish')).fetch('data')
    headers = owner.create_new_auth_token
    item_path = "/api/v1/accounts/#{shop.id}/plugent/catalogue/#{item.id}"
    id = saved.fetch('id')
    revision = saved.fetch('revision')
    item_revision = item.revision

    expect(saved).to include('publication_status' => 'published', 'assistant_eligible' => true)
    expect(unlinked).to include('publication_status' => 'published', 'assistant_eligible' => true)
    [nil, 'hidden', 'visible'].each do |status|
      if status
        as_runtime { patch item_path, params: { status: status, revision: item_revision, publish: status == 'visible' }, headers: headers, as: :json }
        expect(response).to have_http_status(:ok)
        item_revision = response.parsed_body.dig('data', 'revision')
      end

      eligible = status != 'hidden'
      as_runtime { get path, headers: headers, as: :json }
      expect(response).to have_http_status(:ok)
      entries = response.parsed_body.fetch('data').index_by { |entry| entry.fetch('id') }
      expect(entries.fetch(id)).to include(
        'publication_status' => 'published', 'assistant_eligible' => eligible, 'revision' => revision, 'active' => true
      )
      expect(entries.fetch(unlinked.fetch('id'))).to include('assistant_eligible' => true)
      if eligible
        expect(knowledge('receipt', item_id: item.id).pluck(:id)).to contain_exactly(id, unlinked.fetch('id'))
      else
        knowledge('receipt', item_id: item.id, error: 'invalid_scope')
      end
      expect(knowledge('receipt').pluck(:id)).to eq([unlinked.fetch('id')])
      knowledge('receipt', account: other_shop, actor: other_owner, item_id: item.id, error: 'invalid_scope')
    end

    foreign_headers = other_owner.create_new_auth_token
    as_runtime { get path(other_shop), headers: foreign_headers, as: :json }
    expect(response.parsed_body.fetch('data')).to be_empty
  end

  it 'stores private, inactive and expired entries without exposing them to the assistant', :aggregate_failures do
    private_note = save_knowledge(receipt.merge(title: 'Supplier ledger', review_decision: 'private')).fetch('data')
    inactive = save_knowledge(receipt.merge(title: 'Closed schedule', review_decision: 'inactive')).fetch('data')
    expired = save_knowledge(
      receipt.merge(title: 'Expired promotional offer', review_decision: 'publish', timed_offer: true, expires_at: 1.day.ago.iso8601)
    ).fetch('data')
    expect(private_note).to include('publication_status' => 'private', 'assistant_eligible' => false, 'private_entry' => true, 'active' => false)
    expect(inactive).to include('publication_status' => 'inactive', 'assistant_eligible' => false, 'private_entry' => false, 'active' => false)
    expect(expired).to include('publication_status' => 'expired', 'assistant_eligible' => false, 'active' => true)
    expect(Plugent::KnowledgeEntry.where(account: shop).count).to eq(3)
    expect(knowledge('receipt')).to be_empty
  end

  it 'rejects contradictory review choices, invalid expiry and a foreign product link' do
    foreign = Plugent::CatalogueItem.create!(account: other_shop, name: 'Beta item', kind: 'product', price_mode: 'quote')
    [
      [receipt.merge(review_decision: 'autopublish'), 'review_decision'],
      [receipt.merge(review_decision: 'private', active: true), 'review_decision'],
      [receipt.merge(review_decision: 'publish', catalogue_item_id: foreign.id), 'catalogue_item_id'],
      [receipt.merge(review_decision: 'publish', timed_offer: true), 'expires_at'],
      [receipt.merge(review_decision: 'publish', expires_at: 'tomorrow'), 'expires_at']
    ].each do |fields, invalid|
      result = save_knowledge(fields)
      expect(response).to have_http_status(:unprocessable_content)
      expect(result.dig('error', 'fields')).to include(invalid)
    end
    expect(Plugent::KnowledgeEntry.where(account: shop)).to be_empty
  end

  it 'verifies scoped reads, revisions, stale writes and explicit unpublishing', :aggregate_failures do
    item = Plugent::CatalogueItem.create!(account: shop, name: 'Alpha jacket', kind: 'product', price_mode: 'quote')
    saved = save_knowledge(receipt.merge(review_decision: 'publish', catalogue_item_id: item.id)).fetch('data')
    id = saved.fetch('id')
    revision = saved.fetch('revision')
    expect(knowledge('receipt')).to be_empty
    expect(knowledge('receipt', item_id: item.id)).to contain_exactly(hash_including(id: id, revision: revision))
    updated = revise(id, { revision: revision, body: 'Show the receipt to staff.', confirm_ongoing: true }).fetch('data')
    expect(updated).to include('revision' => revision + 1, 'publication_status' => 'published')
    expect(knowledge('receipt', item_id: item.id)).to contain_exactly(
      hash_including(id: id, revision: revision + 1, body: 'Show the receipt to staff.')
    )
    expect(revise(id, { revision: revision, active: false }).dig('error', 'code')).to eq('stale_revision')
    inactive = revise(id, { revision: revision + 1, active: false }).fetch('data')
    expect(inactive).to include('revision' => revision + 2, 'publication_status' => 'inactive')
    expect(knowledge('receipt', item_id: item.id)).to be_empty
  end

  it 'preserves direct owner writes and rejects staff and cross-shop writes' do
    save_knowledge(receipt.merge(review_decision: 'publish'), actor: staff)
    expect(response).to have_http_status(:forbidden)
    save_knowledge(receipt.merge(review_decision: 'publish'), actor: other_owner)
    expect(response).to have_http_status(:not_found)

    saved = save_knowledge(receipt.merge(active: true, private_entry: false)).fetch('data')
    expect(knowledge('receipt')).to contain_exactly(hash_including(id: saved.fetch('id')))
    revise(saved.fetch('id'), { revision: saved.fetch('revision'), active: false }, account: other_shop, actor: other_owner)
    expect(response).to have_http_status(:not_found)
    expect(Plugent::KnowledgeEntry.find(saved.fetch('id'))).to be_active
  end

  it 'keeps dismissed knowledge gaps closed until explicit owner reopening and rejects staff/foreign access (F1)', :aggregate_failures do
    gaps_path = "/api/v1/accounts/#{shop.id}/plugent/knowledge/gaps"
    gap = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::KnowledgeGap.create!(account_id: shop.id, topic: 'allergens')
    end
    delete "#{gaps_path}/#{gap.id}", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)

    get gaps_path, headers: owner.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data')).to be_empty

    get gaps_path, params: { include_dismissed: 'true' }, headers: owner.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data')).to contain_exactly(hash_including('id' => gap.id, 'topic' => 'allergens'))

    post "#{gaps_path}/#{gap.id}/reopen", headers: staff.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    post "/api/v1/accounts/#{other_shop.id}/plugent/knowledge/gaps/#{gap.id}/reopen",
         headers: other_owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    post "#{gaps_path}/#{gap.id}/reopen", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig('data', 'dismissed_at')).to be_nil

    get gaps_path, headers: owner.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data')).to contain_exactly(hash_including('id' => gap.id, 'topic' => 'allergens'))
  end
end
