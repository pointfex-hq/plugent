# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Owner Test Chat recording', type: :request do
  self.use_transactional_tests = false
  include ActiveJob::TestHelper

  let(:shop) { create(:account) }
  let(:owner) { create(:user, account: shop, role: :administrator) }
  let(:other) { create(:user, account: shop, role: :administrator) }
  let(:outsider_shop) { create(:account) }
  let(:outsider) { create(:user, account: outsider_shop, role: :administrator) }
  let(:row) do
    { turn_id: SecureRandom.uuid, session_key: SecureRandom.uuid, sequence: 1,
      text: 'Is fictional AB-1 in stock?', policy_revision: 0 }
  end
  let(:payload) do
    { outcome: 'answer', reason_code: 'agent_answer', language: 'en',
      reply_text: 'Fictional AB-1 is in stock.', sources: [], evidence_dependencies: [], handoff: nil }
  end

  before do
    [shop, owner, other, outsider_shop, outsider]
    allow(Plugent::Assistant::PreviewTranscript).to receive(:enabled?).and_return(true)
  end

  after do
    if @request_id
      store = Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id)
      Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
           .del(store.send(:key, @request_id))
    end
    [shop, outsider_shop].each do |account|
      next unless account.persisted?

      account.account_users.delete_all
      account.destroy!
    end
    [owner, other, outsider].each { |user| user.destroy! if user.persisted? }
  end

  it 'records an accepted turn once and reloads it through the Owner history API' do
    2.times { Plugent::Assistant::PreviewTranscript.record(account_id: shop.id, actor: owner, row: row, payload: payload) }
    expect(Plugent::Assistant::PreviewTranscript.history(account_id: shop.id, actor: owner).length).to eq(1)

    get "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('data').sole).to include(
      'turn_id' => row.fetch(:turn_id), 'message' => row.fetch(:text), 'reply_text' => payload.fetch(:reply_text)
    )
    expect(response.headers['Cache-Control']).to eq('private, no-store')
  end

  it 'records a worker-accepted reply before the Owner refreshes Test Chat' do
    runtime = instance_double(Plugent::Assistant::AgentRuntime)
    allow(Plugent::Assistant::AgentRuntime).to receive(:new).and_return(runtime)
    allow(runtime).to receive(:call).and_return(payload)
    @request_id = SecureRandom.uuid

    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns",
           params: { request_id: @request_id, text: row.fetch(:text) },
           headers: owner.create_new_auth_token, as: :json
    end

    expect(Plugent::Assistant::PreviewTranscript.history(account_id: shop.id, actor: owner).map(&:turn_id)).to include(@request_id)
  end

  it 'hides minimized input and never records a suppressed or proposed turn' do
    Plugent::Assistant::PreviewTranscript.record(account_id: shop.id, actor: owner,
                                                 row: row.merge(minimized: true, text: ''), payload: payload)
    Plugent::Assistant::PreviewTranscript.record(account_id: shop.id, actor: owner,
                                                 row: row, payload: payload.merge(outcome: 'suppressed'))
    expect(Plugent::Assistant::PreviewTranscript.history(account_id: shop.id, actor: owner)).to be_empty
  end

  it 'suppresses a previously recorded claim when its source is no longer current' do
    stale = payload.merge(sources: [{ kind: 'catalogue_item', id: 999_999, revision: 1,
                                      label: 'Fictional AB-1', fields_used: ['price_bdt'] }])
    Plugent::Assistant::PreviewTranscript.record(account_id: shop.id, actor: owner, row: row, payload: stale)

    get "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns", headers: owner.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data').sole).to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence',
                                                               'reply_text' => nil)
    expect(response.body).not_to include('Fictional AB-1 is in stock.')
  end

  it 'keeps history scoped to the owner and tenant at the API boundary' do
    Plugent::Assistant::PreviewTranscript.record(account_id: shop.id, actor: owner, row: row, payload: payload)
    get "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns", headers: other.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data')).to eq([])
    get "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns", headers: outsider.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'denies cross-shop and cross-owner reads under a restricted PostgreSQL role' do
    Plugent::Assistant::PreviewTranscript.record(account_id: shop.id, actor: owner, row: row, payload: payload)
    role_name = "plugent_preview_rls_#{Process.pid}"
    connection = ActiveRecord::Base.connection
    connection.execute("CREATE ROLE #{role_name} NOSUPERUSER NOBYPASSRLS NOINHERIT")
    connection.execute("GRANT USAGE ON SCHEMA plugent TO #{role_name}")
    connection.execute("GRANT SELECT ON public.accounts, public.account_users, plugent.preview_transcript_turns TO #{role_name}")
    [[shop, owner, 1], [shop, other, 0], [outsider_shop, outsider, 0]].each do |account, actor, expected|
      Plugent::ShopContext.with(account_id: account.id, actor: actor) do
        connection.execute("SET LOCAL ROLE #{role_name}")
        count = connection.select_value('SELECT count(*) FROM plugent.preview_transcript_turns').to_i
        expect(count).to eq(expected)
      end
    end
  ensure
    connection&.execute('RESET ROLE')
    connection&.execute("DROP OWNED BY #{role_name}") if role_name
    connection&.execute("DROP ROLE IF EXISTS #{role_name}") if role_name
  end
end
