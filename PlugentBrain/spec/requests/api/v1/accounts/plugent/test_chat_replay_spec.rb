# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'Owner Test Chat replay', type: :request do
  include PlugentPublication
  self.use_transactional_tests = false

  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:shop) { create(:account) }
  let(:owner) { create(:user, account: shop, role: :administrator) }
  let(:other) { create(:user, account: shop, role: :administrator) }
  let(:base) { "/api/v1/accounts/#{shop.id}/plugent" }
  let(:path) { "#{base}/test_chat/turns" }
  let(:id) { SecureRandom.uuid }
  let(:params) { { request_id: id, text: 'Price?' } }
  let(:store) { Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id) }
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }

  after do
    redis.del(store.send(:key, id))
    Plugent::ShopContext.with(account_id: shop.id, actor: other, write: true) do
      Plugent::CatalogueItem.where(account_id: shop.id).delete_all
      Plugent::BusinessSetting.where(account_id: shop.id).delete_all
    end
    shop.account_users.delete_all
    [owner, other, shop].each(&:destroy!)
  end

  it 'does not queue a second worker for the same pending request and keeps the server UUID out of the body' do
    2.times { post path, params: params, headers: owner.create_new_auth_token, as: :json }
    jobs = enqueued_jobs.select { |entry| entry[:job] == Plugent::PreviewTurnJob }
    expect(jobs.size).to eq(1)
    expect(jobs.first[:args].last).not_to eq(id)
    expect(response.body).not_to include(jobs.first[:args].last)
  end

  it 'leaves a queued message unread if the owner is removed before the worker starts' do
    post path, params: params, headers: owner.create_new_auth_token, as: :json
    owner.account_users.where(account: shop).delete_all
    expect(Plugent::Assistant::AgentRuntime).not_to receive(:new)
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob)
    expect(store.show(id)).to include(status: 'queued')
    get "#{path}/#{id}", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'does not expose queued data, polling or replay during deletion' do
    post path, params: params, headers: owner.create_new_auth_token, as: :json
    shop.update!(custom_attributes: { 'marked_for_deletion_at' => Time.current.iso8601 })
    get "#{path}/#{id}", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)
    post path, params: params, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)
  ensure
    shop.update!(custom_attributes: {})
  end

  it 'answers sensitive-only messages locally and never records a seller knowledge gap' do
    expect(Plugent::Assistant::AgentRuntime).not_to receive(:new)
    expect(Plugent::KnowledgeGapCapture).not_to receive(:record)
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: params.merge(text: 'My OTP is 583491'), headers: owner.create_new_auth_token, as: :json
    end
    expect(poll).to include('outcome' => 'clarify', 'reason_code' => 'preview_private_input')
    expect(response.body).not_to include('583491')
  end

  it 'keeps payment proof out of the queue and creates only a local preview handoff' do
    expect(Plugent::Assistant::AgentRuntime).not_to receive(:new)
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: params.merge(text: 'Paid via bKash, trx id FICTIONALZZ'), headers: owner.create_new_auth_token, as: :json
    end
    expect(poll).to include('outcome' => 'would_handoff', 'reason_code' => 'payment_proof')
    expect(response.body).not_to include('FICTIONALZZ')
    expect(redis.get(store.send(:key, id))).not_to include('FICTIONALZZ')
  end

  it 'rechecks a demoted administrator on a second dispatch and discards the pending reply' do
    runtime = instance_double(Plugent::Assistant::AgentRuntime)
    allow(Plugent::Assistant::AgentRuntime).to receive(:new).and_return(runtime)
    expect(runtime).to receive(:call) do |**args|
      expect(args.fetch(:turn_id)).not_to eq(id)
      guard = args.fetch(:dispatch_guard)
      expect(guard.call).to be(true)
      owner.account_users.find_by!(account: shop).update!(role: :agent)
      expect(guard.call).to be(false)
      { outcome: 'answer', reason_code: 'agent_answer', language: 'en', reply_text: 'Must never appear' }
    end
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: params, headers: owner.create_new_auth_token, as: :json
    end
    expect(store.show(id)).to include(status: 'failed', reason_code: 'owner_required')
    expect(redis.get(store.send(:key, id))).not_to include('Must never appear')
    get "#{path}/#{id}", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
  end

  it 'discards a response if the signing key changes between the last dispatch and completion' do
    runtime = instance_double(Plugent::Assistant::AgentRuntime)
    allow(Plugent::Assistant::AgentRuntime).to receive(:new).and_return(runtime)
    expect(runtime).to receive(:call) do |**args|
      expect(args.fetch(:dispatch_guard).call).to be(true)
      allow(Rails.application).to receive(:message_verifier).and_call_original
      rotated = ActiveSupport::MessageVerifier.new(SecureRandom.hex(32))
      allow(Rails.application).to receive(:message_verifier).with('plugent_test_chat').and_return(rotated)
      { outcome: 'answer', reason_code: 'agent_answer', language: 'en', reply_text: 'Withdrawn reply' }
    end
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: params, headers: owner.create_new_auth_token, as: :json
    end
    expect(redis.get(store.send(:key, id))).not_to include('Withdrawn reply')
  end

  it 'retains only untrusted public choices in the agent message and committed history' do
    runtime = instance_double(Plugent::Assistant::AgentRuntime)
    allow(Plugent::Assistant::AgentRuntime).to receive(:new).and_return(runtime)
    expect(Plugent::KnowledgeGapCapture).not_to receive(:record)
    expect(runtime).to receive(:call) do |**args|
      expect(args.fetch(:message)).to eq('XL Banani [omitted]')
      { outcome: 'answer', reason_code: 'agent_answer', language: 'en', reply_text: 'XL',
        memory_proposal: { expected_version: 0, user_message: args.fetch(:message), assistant_message: 'XL', state: { policy_revision: 0 } } }
    end
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: params.merge(text: 'XL Banani 01700-000-000'), headers: owner.create_new_auth_token, as: :json
    end
    expect(poll).to include('status' => 'completed')
    conversation = "preview:#{store.send(:read, id).fetch(:session_key)}"
    history = Plugent::Assistant::ConversationMemory.new.read(account_id: shop.id, session_key: conversation, policy_revision: 0)
    expect(history.pluck(:content)).to eq(['XL Banani [omitted]', 'XL'])
  end

  def complete_turn(cards: [])
    store.create(request_id: id, text: params[:text], preview_session_id: nil, policy_revision: 0) if cards.empty?
    row = store.claim(id)
    result = { outcome: 'answer', language: 'en', reply_text: 'old-answer', trace: { model: 'old-model' },
               sources: [{ label: 'old-source' }], cards: cards, handoff: { reason: 'old-handoff' } }
    store.complete(id, row, result)
  end

  def replay
    post path, params: params, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:accepted)
    response.parsed_body.fetch('data')
  end

  def poll
    get "#{path}/#{id}", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    response.parsed_body.fetch('data')
  end

  def update_settings(revision, fields)
    patch "#{base}/settings", params: fields.merge(revision: revision), headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.dig('meta', 'preview_mode')).to eq('Verified')
    response.parsed_body.dig('meta', 'test_chat')
  end

  it 'requires an exact active draft to replace text and preserves normal busy admission', :aggregate_failures do
    first = replay
    old = store.claim(id)
    replacement_id = SecureRandom.uuid
    payload = { request_id: replacement_id, preview_session_id: first.fetch('preview_session_id'), text: 'na XL' }
    post path, params: payload, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)

    post path, params: payload.merge(replacement: { turn_id: id, previous_text: params.fetch(:text) }),
               headers: other.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)

    post path, params: payload.merge(replacement: { turn_id: id, previous_text: params.fetch(:text) }),
               headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:accepted)
    expect(store.claim(replacement_id)[:text]).to eq("Price?\nna XL")
    expect(store.current_claim?(id, old[:claim_token])).to be(false)
    expect(poll).to include('status' => 'superseded')
  ensure
    store.cancel(replacement_id) if replacement_id
  end

  context 'when preview rate is exhausted' do
    def exhaust_preview_rate
      budget = Plugent::Assistant::ReplyBudget.new
      Plugent::Assistant::ReplyBudget::PREVIEW_TURNS_PER_MINUTE.times do
        expect(budget.rate(shop.id, "preview-owner:#{owner.id}")).to be_nil
      end
      expect(Plugent::Assistant::AgentRuntime).not_to receive(:new)
    end

    def capped_turn(text, session = nil)
      body = { request_id: session ? SecureRandom.uuid : id, text: text, preview_session_id: session }.compact
      perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
        post path, params: body, headers: owner.create_new_auth_token, as: :json
      end
      expect(response).to have_http_status(:accepted)
      store.show(body[:request_id])
    end

    it 'commits a local complaint handoff once and preserves waiting until resume', :aggregate_failures do
      exhaust_preview_rate
      first = capped_turn('SMK-1750 er dam koto? ager order ta chera ashche!')
      expect(first).to include(outcome: 'would_handoff', reason_code: 'human_needed')
      expect(poll.fetch('reply_text')).not_to include('1750')
      session = first.fetch(:preview_session_id)
      expect(capped_turn('Order arrived damaged', session)).to include(reason_code: 'waiting_for_human')
      post "#{base}/test_chat/resume", params: { preview_session_id: session, handoff_turn_id: id },
                                       headers: owner.create_new_auth_token, as: :json
      expect(response).to have_http_status(:no_content)
      expect(capped_turn('Price?', session)).to include(reason_code: 'customer_rate_limited', handoff: nil)
    end

    it 'keeps routine payment questions capped' do
      exhaust_preview_rate
      expect(capped_turn('Can I pay by card?')).to include(outcome: 'safe_fallback', reason_code: 'customer_rate_limited', handoff: nil)
    end

    it 'routes an explicit request for a human without model work' do
      exhaust_preview_rate
      expect(capped_turn('I want to talk to a human')).to include(outcome: 'would_handoff', reason_code: 'human_requested')
    end
  end

  it 'suppresses replies after a complaint until the owner resumes the current handoff', :aggregate_failures do
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: { request_id: id, text: 'Price? Ager order ta chera ashche.' }, headers: owner.create_new_auth_token, as: :json
    end
    expect(response).to have_http_status(:accepted)
    handoff = poll
    expect(handoff).to include('outcome' => 'would_handoff', 'reason_code' => 'human_needed')
    expect(handoff.fetch('reply_text')).not_to match(/notified|will connect/i)
    session = handoff.fetch('preview_session_id')
    waiting_id = SecureRandom.uuid
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: { request_id: waiting_id, preview_session_id: session, text: 'Hello' }, headers: owner.create_new_auth_token, as: :json
    end
    expect(store.show(waiting_id)).to include(outcome: 'suppressed', reason_code: 'waiting_for_human')
    pending_id = SecureRandom.uuid
    post path, params: { request_id: pending_id, preview_session_id: session, text: 'Hello' }, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:accepted)

    resume = { preview_session_id: session, handoff_turn_id: id }
    post "#{base}/test_chat/resume", params: resume, headers: other.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    post "#{base}/test_chat/resume", params: resume, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    expect(store.claim(pending_id)).to be_nil
    expect(store.show(pending_id)).to include(status: 'superseded')
    post "#{base}/test_chat/resume", params: resume, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)
    resumed_id = SecureRandom.uuid
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: { request_id: resumed_id, preview_session_id: session, text: 'Hello' }, headers: owner.create_new_auth_token, as: :json
    end
    expect(store.show(resumed_id)).to include(status: 'completed')
    expect(store.show(resumed_id)[:reason_code]).not_to eq('waiting_for_human')
  ensure
    [waiting_id, pending_id, resumed_id].compact.each { |turn| store.cancel(turn) }
  end

  it 'only exposes deduplicated structured knowledge gaps to the scoped owner', :aggregate_failures do
    capture = Plugent::KnowledgeGapCapture
    2.times do
      capture.record(account_id: shop.id, actor: owner, message: 'Is there a warranty? SECRET_FIXTURE', reason: 'evidence_unavailable')
    end
    capture.record(account_id: shop.id, actor: owner, message: 'What allergens?', reason: 'provider_timeout')
    get "#{base}/knowledge/gaps", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    rows = response.parsed_body.fetch('data')
    expect(rows).to contain_exactly(include('topic' => 'warranty'))
    expect(response.body).not_to include('SECRET_FIXTURE')

    delete "#{base}/knowledge/gaps/#{rows.sole.fetch('id')}", headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    get "#{base}/knowledge/gaps", headers: owner.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data')).to eq([])
  end

  it 'rejects a correction carrying an expired signed preview session' do
    first = replay
    body = { request_id: SecureRandom.uuid, preview_session_id: first.fetch('preview_session_id'), text: 'na XL',
             replacement: { turn_id: id, previous_text: params.fetch(:text) } }
    travel 31.minutes do
      post path, params: body, headers: owner.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  it 'suppresses replay on revision change even after global re-enable', :aggregate_failures do
    complete_turn
    expect(replay).to eq(poll)
    expect(response.body).not_to include('old-model')
    expect(update_settings(0, assistant_enabled: false)).to eq('enabled' => false, 'reason' => 'global_disabled')
    expect(replay).to include('outcome' => 'suppressed', 'reply_text' => nil, 'sources' => [], 'cards' => [], 'trace' => nil, 'handoff' => nil)
    expect(replay).to eq(poll)
    expect(update_settings(1, assistant_enabled: true)).to eq('enabled' => true, 'reason' => nil)
    expect(replay.fetch('outcome')).to eq('suppressed')
  end

  it 'honors the environment switch without a revision change or another job', :aggregate_failures do
    complete_turn
    before_usage = Plugent::Assistant::ReplyBudget.new.usage(shop.id)
    ClimateControl.modify(PLUGENT_TEST_CHAT_DISABLED: 'true') do
      get "#{base}/settings", headers: owner.create_new_auth_token
      expect(response.parsed_body.dig('meta', 'test_chat', 'reason')).to eq('environment_disabled')
      expect(replay).to eq(poll)
      expect(replay.fetch('outcome')).to eq('suppressed')
    end
    expect(enqueued_jobs.pluck(:job)).not_to include(Plugent::PreviewTurnJob)
    expect(Plugent::Assistant::ReplyBudget.new.usage(shop.id)).to eq(before_usage)
  end

  it 'reports the channel override separately from the editable global flag' do
    complete_turn
    override = { test_chat: { assistant_enabled: false } }
    expect(update_settings(0, assistant_channel_overrides: override)).to eq('enabled' => false, 'reason' => 'channel_disabled')
    expect(response.parsed_body.dig('data', 'assistant_enabled')).to be(true)
    expect(replay.fetch('outcome')).to eq('suppressed')
    expect(replay).to eq(poll)
  end

  it 'isolates another owner and denies replay after loss of the owner role' do
    complete_turn
    session = poll.fetch('preview_session_id')
    post path, params: params.merge(preview_session_id: session), headers: other.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
    get "#{path}/#{id}", headers: other.create_new_auth_token
    expect(response).to have_http_status(:not_found)
    owner.account_users.find_by!(account: shop).update!(role: :agent)
    post path, params: params, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(response.body).not_to include('old-answer')
  end

  context 'with text-only acceptance enabled' do
    around { |example| ClimateControl.modify(PLUGENT_PHOTO_MATCHING_DISABLED: 'true') { example.run } }

    before { allow(Plugent::Assistant::PhotoEncoder).to receive(:configured?).and_return(true) }

    def image_upload
      Rack::Test::UploadedFile.new(Rails.root.join('spec/assets/sample.png').to_s, 'image/png')
    end

    it 'rejects preview photos before and after setup but still queues text', :aggregate_failures do
      post path, params: params.merge(photo: image_upload), headers: owner.create_new_auth_token
      expect(response).to have_http_status(:service_unavailable)
      expect(response.body).to include('photo_encoder_unavailable')
      update_settings(0, assistant_enabled: true)
      post path, params: params.merge(photo: image_upload), headers: owner.create_new_auth_token
      expect(response).to have_http_status(:service_unavailable)
      expect(replay.fetch('status')).to eq('queued')
    end

    it 'suppresses cached suggestions on poll and replay', :aggregate_failures do
      store.create(request_id: id, text: params[:text], preview_session_id: nil, policy_revision: 0)
      complete_turn(cards: [{ id: 1 }])
      expect(poll).to include('cards' => [], 'reply_text' => nil)
      expect(replay).to include('cards' => [], 'reply_text' => nil)
    end

    it 'keeps catalogue uploads and deletion available without indexing', :aggregate_failures do
      item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
        Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Shirt', status: 'visible', price_mode: 'fixed', price_bdt: 100)
      end
      media = "#{base}/catalogue/#{item.id}/media"
      post media, params: { file: image_upload }, headers: owner.create_new_auth_token
      expect(response).to have_http_status(:created)
      expect(enqueued_jobs.pluck(:job)).not_to include(Plugent::IndexCataloguePhotoJob)
      delete "#{media}/#{response.parsed_body.dig('data', 'id')}", headers: owner.create_new_auth_token
      expect(response).to have_http_status(:no_content)
    end
  end

  it 'refreshes a hidden photo match on both replay and poll' do
    allow(Plugent::Assistant::PreviewPolicy).to receive(:photo_matching_disabled?).and_return(false)
    item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Hidden', status: 'hidden', price_mode: 'fixed', price_bdt: 100)
    end
    allow(Plugent::Assistant::PhotoEncoder).to receive(:configured?).and_return(true)
    allow(Plugent::Assistant::PreviewPhotoPayloads).to receive(:new).and_return(instance_double(Plugent::Assistant::PreviewPhotoPayloads,
                                                                                                set: true, take: nil, delete: true))
    file = Rails.root.join('spec/assets/sample.png')
    upload = Rack::Test::UploadedFile.new(file.to_s, 'image/png')
    post path, params: params.merge(photo: upload), headers: owner.create_new_auth_token
    expect(response).to have_http_status(:accepted)
    complete_turn(cards: [{ id: item.id }])
    upload = Rack::Test::UploadedFile.new(file.to_s, 'image/png')
    post path, params: params.merge(photo: upload), headers: owner.create_new_auth_token
    expect(response).to have_http_status(:accepted)
    data = response.parsed_body.fetch('data')
    expect(data).to eq(poll)
    expect(data).to include('reason_code' => 'photo_no_match', 'cards' => [], 'sources' => [])
  end

  it 'rejects a distinct concurrent submission in the same session with 409 preview_turn_busy without enqueuing a duplicate job' do
    post path, params: params, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:accepted)
    session_token = response.parsed_body.dig('data', 'preview_session_id')
    expect(enqueued_jobs.count { |j| j[:job] == Plugent::PreviewTurnJob }).to eq(1)

    post path, params: { request_id: SecureRandom.uuid, preview_session_id: session_token, text: 'Concurrent second message' },
               headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body.dig('error', 'code')).to eq('preview_turn_busy')
    expect(enqueued_jobs.count { |j| j[:job] == Plugent::PreviewTurnJob }).to eq(1)

    store.cancel(id)
  end

  it 'suppresses a completed turn and invalidates Redis memory on read when a cited product price changes' do
    item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Silk Panjabi', sku: 'SLK-1',
        status: 'visible', price_mode: 'fixed', price_bdt: 1500, stock: 5
      )
    end
    publish_fixture(shop, owner)
    created = store.create(request_id: id, text: 'Price of SLK-1?', preview_session_id: nil, policy_revision: 0)
    claimed = store.claim(id)
    session_key = "preview:#{claimed.fetch(:session_key)}"
    memory = Plugent::Assistant::ConversationMemory.new(redis: redis)
    result = {
      outcome: 'answer', reason_code: 'agent_answer', language: 'en', reply_text: 'Silk Panjabi costs ৳1500.',
      sources: [{ id: item.id, kind: 'catalogue_item', label: 'Silk Panjabi', revision: item.revision, fields_used: %w[price] }]
    }
    proposal = {
      expected_version: 0, user_message: 'Price of SLK-1?', assistant_message: 'Silk Panjabi costs ৳1500.',
      state: { 'policy_revision' => 0, 'selected_item' => { 'id' => item.id, 'name' => 'Silk Panjabi' } }
    }
    expect(store.complete_with_memory(id, claimed, result, memory: memory, memory_proposal: proposal)).to be(true)
    expect(poll).to include('outcome' => 'answer', 'reply_text' => 'Silk Panjabi costs ৳1500.')

    # Seller edits the product price, bumping revision after Redis commit.
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      item.update!(price_bdt: 1950, revision: item.revision + 1)
    end
    publish_fixture(shop, owner)

    stale = poll
    expect(stale).to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence', 'reply_text' => nil, 'sources' => [])
    expect(memory.read_snapshot(account_id: shop.id, session_key: session_key, policy_revision: 0)).to eq(
      version: 0, history: [], state: {}
    )
    expect(created[:turn_id]).to eq(id)
  end

  it 'rechecks knowledge at exact expiry including completed replay and rejects commercial overrides' do
    entry = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::KnowledgeEntry.create!(account: shop, title: 'Visit', kind: 'hours', body: 'Ring twice.', active: true, expires_at: 2.minutes.from_now)
    end
    publish_fixture(shop, owner)
    store.create(request_id: id, text: params[:text], preview_session_id: nil, policy_revision: 0)
    source = { id: entry.id, kind: 'faq', revision: entry.revision, fields_used: ['body'] }
    store.complete(id, store.claim(id), { outcome: 'answer', reply_text: entry.body, sources: [source], language: 'en' })
    expect(poll['reply_text']).to eq('Ring twice.')
    travel_to entry.expires_at, with_usec: true do
      expect(poll).to include('outcome' => 'suppressed', 'reply_text' => nil)
      expect(post_replay_with_body(path, params)).to include('outcome' => 'suppressed', 'reply_text' => nil)
    end
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { entry.update!(body: 'Price: 10 BDT. In stock.') }
    publish_fixture(shop, owner)
    expect(poll['outcome']).to eq('suppressed')
  ensure
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { entry&.destroy! }
  end

  it 'suppresses GET and POST replay of a cached quote or legacy fee when a qualifying delivery policy is published (F2)', :aggregate_failures do
    item, setting = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      s = Plugent::BusinessSetting.create!(account_id: shop.id, language: 'en', tone: 'friendly', delivery_fee_bdt: 120)
      i = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Nila XL Shirt', sku: 'NILA-F2',
                                         status: 'visible', price_mode: 'fixed', price_bdt: 1550, stock: 5)
      [i, s]
    end
    publish_fixture(shop, owner)
    store.create(request_id: id, text: '2 Nila XL Sylhet?', preview_session_id: nil, policy_revision: setting.revision)
    claimed = store.claim(id)
    result = {
      outcome: 'answer', reason_code: 'agent_answer', language: 'en',
      reply_text: 'Subtotal ৳3100.00. Delivery ৳120.00. Total ৳3220.00.',
      evidence_dependencies: [{ 'kind' => 'delivery_policy_absent', 'item_ids' => [item.id] }],
      sources: [{ id: item.id, kind: 'catalogue_item', revision: item.revision, fields_used: %w[price_bdt stock] },
                { id: setting.id, kind: 'business_setting', revision: setting.revision, fields_used: ['delivery_fee_bdt'] }]
    }
    store.complete(id, claimed, result)
    expect(poll).to include('outcome' => 'answer', 'reply_text' => include('3220.00'))
    expect(poll).not_to have_key('evidence_dependencies')

    policy = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::KnowledgeEntry.create!(account_id: shop.id, kind: 'delivery', title: 'Free over 2 XL',
                                      body: 'Delivery free for 2+ XL.', active: true, private_entry: false)
    end
    publish_fixture(shop, owner)
    expect(poll).to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence', 'reply_text' => nil, 'sources' => [])
    replayed = post_replay_with_body(path, params.merge(text: '2 Nila XL Sylhet?'))
    expect(replayed).to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence', 'reply_text' => nil)

    legacy_id = seed_legacy_quote_turn(claimed.fetch(:session_key), setting.revision, result[:sources])
    get "#{path}/#{legacy_id}", headers: owner.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data')).to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence')

    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { policy.destroy! }
    expect(poll).to include('outcome' => 'answer', 'reply_text' => include('3220.00'))
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      setting.update!(delivery_fee_bdt: 150, revision: setting.revision + 1)
    end
    publish_fixture(shop, owner)
    expect(poll).to include('outcome' => 'suppressed', 'reply_text' => nil)
    expect(fresh_quote_for(item.id)[:data]).to include(subtotal_bdt: '3100.00', delivery_fee_bdt: '150.00', total_bdt: '3250.00')
  ensure
    redis.del(store.send(:key, legacy_id)) if legacy_id
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { Plugent::KnowledgeEntry.where(account_id: shop.id).delete_all }
  end

  def seed_legacy_quote_turn(session_key, revision, sources)
    legacy_id = SecureRandom.uuid
    token = Rails.application.message_verifier('plugent_test_chat').generate([shop.id, owner.id, session_key], expires_in: 60)
    redis.set(store.send(:key, legacy_id),
              JSON.generate(turn_id: legacy_id, preview_session_id: token, status: 'completed', outcome: 'answer', reason_code: 'agent_answer',
                            language: 'en', session_key: session_key, policy_revision: revision,
                            reply_text: 'Subtotal ৳3100.00. Delivery ৳120.00. Total ৳3220.00.', sources: sources), ex: 60)
    legacy_id
  end

  def fresh_quote_for(item_id)
    context = Plugent::AssistantContext.for_owner_preview(account_id: shop.id, actor: owner)
    Plugent::Assistant::Tools::CalculateQuote.new.call(
      arguments: { 'lines' => [{ 'item_id' => item_id, 'quantity' => 2 }], 'location' => 'Sylhet' },
      context: context
    )
  end

  def post_replay_with_body(url, body)
    post url, params: body, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:accepted)
    response.parsed_body.fetch('data')
  end

  it 'preserves newer accepted memory, history digest, and selection when stale old turns are polled or replayed (F4)', :aggregate_failures do
    item, setting = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      s = Plugent::BusinessSetting.create!(account_id: shop.id, language: 'en', tone: 'friendly', delivery_fee_bdt: 120)
      i = Plugent::CatalogueItem.create!(account_id: shop.id, kind: 'product', name: 'Nila Cotton Shirt', sku: 'NILA-F4',
                                         status: 'visible', price_mode: 'fixed', price_bdt: 1450, stock: 5)
      [i, s]
    end
    memory = Plugent::Assistant::ConversationMemory.new(redis: redis)
    turn_a = store.create(request_id: id, text: 'Price of Nila A?', preview_session_id: nil, policy_revision: setting.revision)
    claimed_a = store.claim(id)
    convo = "preview:#{claimed_a.fetch(:session_key)}"
    res_a = { outcome: 'answer', reason_code: 'agent_answer', language: 'en', reply_text: '৳1450.00',
              sources: [{ id: item.id, kind: 'catalogue_item', revision: item.revision, fields_used: ['price_bdt'] }] }
    prop_a = { expected_version: 0, user_message: 'Price of Nila A?', assistant_message: '৳1450.00',
               state: { 'policy_revision' => setting.revision, 'selected_item' => { 'id' => item.id, 'name' => 'L Shirt' } } }
    expect(store.complete_with_memory(id, claimed_a, res_a, memory: memory, memory_proposal: prop_a)).to be(true)

    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { item.update!(price_bdt: 1550, revision: 2) }
    id_b = SecureRandom.uuid
    store.create(request_id: id_b, text: 'Price of Nila B?', preview_session_id: turn_a.fetch(:preview_session_id), policy_revision: setting.revision)
    claimed_b = store.claim(id_b)
    res_b = { outcome: 'answer', reason_code: 'agent_answer', language: 'en', reply_text: '৳1550.00',
              sources: [{ id: item.id, kind: 'catalogue_item', revision: 2, fields_used: ['price_bdt'] }] }
    prop_b = { expected_version: 1, user_message: 'Price of Nila B?', assistant_message: '৳1550.00',
               state: { 'policy_revision' => setting.revision, 'selected_item' => { 'id' => item.id, 'name' => 'XL Shirt' } } }
    expect(store.complete_with_memory(id_b, claimed_b, res_b, memory: memory, memory_proposal: prop_b)).to be(true)
    expected_snap = memory.read_snapshot(account_id: shop.id, session_key: convo, policy_revision: setting.revision)
    expected_digest = Digest::SHA256.hexdigest(expected_snap[:history].to_json)

    2.times { expect(poll).to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence', 'reply_text' => nil) }
    expect(post_replay_with_body(path, { request_id: id, text: 'Price of Nila A?' }))
      .to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence')

    after_snap = memory.read_snapshot(account_id: shop.id, session_key: convo, policy_revision: setting.revision)
    expect(after_snap[:version]).to eq(2)
    expect(after_snap[:history].size).to eq(4)
    expect(Digest::SHA256.hexdigest(after_snap[:history].to_json)).to eq(expected_digest)
    expect(after_snap[:state].dig('selected_item', 'name')).to eq('XL Shirt')
  ensure
    redis.del(store.send(:key, id_b)) if id_b
    memory&.clear(account_id: shop.id, session_key: convo) if convo
  end

  it 'captures deduplicated knowledge gaps across Bangla/Banglish, keeps dismissed closed, and logs safely (F1)', :aggregate_failures do
    capture = Plugent::KnowledgeGapCapture
    capture.record(account_id: shop.id, actor: owner, message: 'বাদামী রঙের দাম কত?', reason: 'agent_answer', missing_topics: [])
    capture.record(account_id: shop.id, actor: owner, message: 'badam ache?', reason: 'clarify_policy')
    expect(Plugent::ShopContext.with(account_id: shop.id, actor: owner) { Plugent::KnowledgeGap.where(account_id: shop.id).to_a }).to be_empty

    capture.record(account_id: shop.id, actor: owner, message: '২টা রাইস বক্স? বাদাম আছে?', reason: 'agent_answer', missing_topics: ['allergens'])
    gap = Plugent::ShopContext.with(account_id: shop.id, actor: owner) { Plugent::KnowledgeGap.find_by!(account_id: shop.id, topic: 'allergens') }
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { gap.update!(dismissed_at: Time.current) }
    capture.record(account_id: shop.id, actor: owner, message: 'badam ache?', reason: 'agent_answer', missing_topics: ['allergens'])
    expect(Plugent::ShopContext.with(account_id: shop.id, actor: owner) { gap.reload.dismissed_at }).to be_present

    allow(Plugent::KnowledgeGap).to receive(:create_or_find_by!).and_raise(ActiveRecord::StatementInvalid, 'db down')
    log_buf = StringIO.new
    allow(Rails).to receive(:logger).and_return(Logger.new(log_buf))
    expect do
      capture.record(account_id: shop.id, actor: owner, message: 'SECRET-BUYER-TEXT warranty?', reason: 'agent_answer', missing_topics: ['warranty'])
    end.not_to raise_error
    expect(log_buf.string).to include('plugent_knowledge_gap_capture_failed', 'StatementInvalid')
    expect(log_buf.string).not_to include('SECRET-BUYER-TEXT')
  ensure
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { Plugent::KnowledgeGap.where(account_id: shop.id).delete_all }
  end
end
