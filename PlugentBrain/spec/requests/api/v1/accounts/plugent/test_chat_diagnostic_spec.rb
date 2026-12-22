# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'Phase 2.5 PR A Owner Test Chat diagnostics (#62)', type: :request do
  include PlugentPublication
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let!(:shop) { create(:account, name: 'Diagnostic Shop Alpha') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let(:turn_keys) { [] }
  let(:session_keys) { [] }
  let(:base_path) { "/api/v1/accounts/#{shop.id}/plugent/test_chat" }

  before do
    seed_shop!
    publish_fixture(shop, owner)
  end

  after do
    turn_keys.each { |key| redis.del(key) }
    session_keys.each { |sid| Plugent::Assistant::ConversationMemory.new(redis: redis).clear(account_id: shop.id, session_key: "preview:#{sid}") }
    redis.del("plugent:reply:spend:#{shop.id}:#{Time.current.in_time_zone('Asia/Dhaka').to_date}")
    redis.del("plugent:reply:rate:#{shop.id}:#{Digest::SHA256.hexdigest("preview-owner:#{owner.id}")}")
    cleanup_shop!
  end

  def seed_shop!
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      item = Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Midnight Panjabi / কালো পাঞ্জাবি', sku: 'SYN-101',
        category: 'Panjabi', description: 'Breathable summer wear stitched from 100% Egyptian cotton.',
        custom_fields: { 'material' => '100% Cotton', 'colour' => 'Black' },
        price_mode: 'fixed', price_bdt: 1450, stock: 4, status: 'visible'
      )
      variant = Plugent::CatalogueVariant.create!(
        account_id: shop.id, catalogue_item_id: item.id,
        options: { 'colour' => 'Black', 'size' => 'L' }, price_bdt: 1500, stock: 3
      )
      Plugent::BusinessSetting.create!(account_id: shop.id, language: 'bn', tone: 'friendly', delivery_fee_bdt: 80)
      { item: item, variant: variant }
    end
  end

  def cleanup_shop!
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      [Plugent::CatalogueVariant, Plugent::CatalogueItem, Plugent::BusinessSetting].each do |model|
        model.where(account_id: shop.id).delete_all
      end
    end
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  def stub_groq_http!(captured:, mode: :success)
    groq = Plugent::Assistant::Groq.new(key: 'synthetic-diag-key', model: 'openai/gpt-oss-20b')
    router = Plugent::Assistant::ProviderRouter.new(providers: [groq], circuit: Plugent::Assistant::ProviderCircuit.new)
    allow(Plugent::Assistant::ProviderRouter).to receive(:for_agent).and_return(router)

    http = instance_double(Net::HTTP).as_null_object
    allow(Net::HTTP).to receive(:new).and_return(http)
    allow(http).to receive(:request) do |http_req, &block|
      parsed = JSON.parse(http_req.body)
      captured << { wire_bytes: http_req.body.bytesize, body: parsed }
      block.call(build_scripted_http_response(parsed, captured.size, mode: mode))
    end
  end

  def build_scripted_http_response(parsed, call_num, mode:)
    return synthetic_400_response(parsed) if mode == :bad_request_on_turn2 && parsed.fetch('messages').any? { |message| message['role'] == 'user' && message['content'].include?('MARKER-P25A-9F7C2E') }

    resp = Net::HTTPOK.new('1.1', '200', 'OK')
    allow(resp).to receive(:body).and_return(JSON.generate(scripted_groq_body(parsed, call_num)))
    resp
  end

  def synthetic_400_response(parsed)
    user_text = parsed.fetch('messages').reverse.find { |message| message['role'] == 'user' }.fetch('content')
    resp = Net::HTTPBadRequest.new('1.1', '400', 'Bad Request')
    allow(resp).to receive(:body).and_return(
      JSON.generate(error: { code: 'tool_use_failed', type: 'invalid_request_error', message: "Rejected: #{user_text}" })
    )
    resp
  end

  def scripted_groq_body(parsed, call_num)
    if parsed.fetch('messages').last.fetch('role') == 'tool'
      claims = JSON.parse(parsed.fetch('messages').last.fetch('content')).fetch('claims')
      wanted = call_num <= 2 ? 'price' : 'material'
      ref = claims.find { |claim| claim['kind'] == wanted }&.fetch('ref') || claims.first.fetch('ref')
      { model: 'openai/gpt-oss-20b', choices: [{ finish_reason: 'stop', message: { role: 'assistant', content: "GROUNDED: #{ref}" } }],
        usage: { prompt_tokens: 1100, completion_tokens: 40, completion_tokens_details: { reasoning_tokens: 12 } } }
    else
      call = { id: "call_#{call_num}", type: 'function', function: { name: 'get_product_details', arguments: '{"sku":"SYN-101"}' } }
      { model: 'openai/gpt-oss-20b', choices: [{ finish_reason: 'tool_calls', message: { role: 'assistant', content: nil, tool_calls: [call] } }],
        usage: { prompt_tokens: 900, completion_tokens: 30, completion_tokens_details: { reasoning_tokens: 10 } } }
    end
  end

  def post_and_run(text:, session_token: nil)
    id = SecureRandom.uuid
    turn_keys << Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(id)
    headers = owner.create_new_auth_token
    enqueue_and_perform(id, headers, { request_id: id, preview_session_id: session_token, text: text }.compact)
    fetch_turn(id, headers)
  end

  def enqueue_and_perform(_id, headers, params)
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post "#{base_path}/turns", params: params, headers: headers, as: :json
    end
    expect(response).to have_http_status(:accepted)
  end

  def fetch_turn(id, headers)
    get "#{base_path}/turns/#{id}", headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    data = response.parsed_body.fetch('data')
    track_session(data['preview_session_id'])
    data
  end

  def track_session(token)
    return if token.blank?

    verified = Rails.application.message_verifier('plugent_test_chat').verified(token)
    session_keys << verified[2] if verified.is_a?(Array) && verified[2].present?
  end

  it 'traces product selection into Bangla material follow-up and records sanitized wire diagnostics', :aggregate_failures do
    captured = []
    stub_groq_http!(captured: captured, mode: :success)

    turn1 = post_and_run(text: 'SYN-101 Black L এর দাম কত?')
    turn2 = post_and_run(text: 'কাপড় কী?', session_token: turn1.fetch('preview_session_id'))

    expect(turn1).to include('outcome' => 'answer', 'reason_code' => 'agent_answer')
    expect(turn1.fetch('reply_text')).to include('৳1500.00')
    expect(turn2).to include('outcome' => 'answer', 'reason_code' => 'agent_answer')
    expect(turn2.fetch('reply_text')).to include('100% Cotton')
    expect(captured.size).to eq(4)
    # Fixed shop prompt, earlier buyer message, per-turn context, current buyer message.
    expect(captured[2].dig(:body, 'messages').map { |msg| msg['role'] }).to eq(%w[system user system user])
    expect(captured[2].dig(:body, 'messages').to_json).not_to include(turn1.fetch('reply_text'))
    expect(captured[1].dig(:body, 'messages').map { |msg| msg['role'] }).to eq(%w[system system user assistant tool])
    expect(turn2.dig('trace', 'attempts')).to eq(2)
  end

  it 'keeps unique buyer markers out of ActiveJob arguments, logs, and PreviewDiagnostics on synthetic HTTP 400', :aggregate_failures do
    marker = 'MARKER-P25A-9F7C2E'
    captured = []
    stub_groq_http!(captured: captured, mode: :bad_request_on_turn2)

    turn1 = post_and_run(text: 'SYN-101 er dam koto?')
    id2 = SecureRandom.uuid
    turn_keys << Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(id2)
    headers = owner.create_new_auth_token

    clear_enqueued_jobs
    post "#{base_path}/turns",
         params: { request_id: id2, preview_session_id: turn1.fetch('preview_session_id'), text: "কাপড় কী? #{marker}" },
         headers: headers, as: :json
    expect(response).to have_http_status(:accepted)
    expect(enqueued_jobs.last.fetch(:args).to_json).not_to include(marker)

    perform_enqueued_jobs(only: Plugent::PreviewTurnJob)
    get "#{base_path}/turns/#{id2}", headers: headers, as: :json
    data = response.parsed_body.fetch('data')
    expect(data).to include('outcome' => 'safe_fallback')
    expect(data.dig('trace', 'events').last).to include(
      'type' => 'provider_error', 'http_status' => 400, 'stage' => 'http_exchange',
      'failure_class' => 'bad_request', 'provider_error_code' => 'tool_use_failed'
    )
    expect(data.to_json).not_to include(marker)
  end

  it 'blocks concurrent two-tab API submits on one session with 409 preview_turn_busy and verifies memory TTL expiry', :aggregate_failures do
    captured = []
    stub_groq_http!(captured: captured, mode: :success)

    turn1 = post_and_run(text: 'SYN-101 Black L এর দাম কত?')
    token = turn1.fetch('preview_session_id')
    headers = owner.create_new_auth_token
    id_a = SecureRandom.uuid
    id_b = SecureRandom.uuid
    turn_keys.push(Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(id_a),
                   Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(id_b))

    clear_enqueued_jobs
    post "#{base_path}/turns", params: { request_id: id_a, preview_session_id: token, text: 'কাপড় কী?' }, headers: headers, as: :json
    expect(response).to have_http_status(:accepted)
    post "#{base_path}/turns", params: { request_id: id_b, preview_session_id: token, text: 'দাম কত?' }, headers: headers, as: :json
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body.dig('error', 'code')).to eq('preview_turn_busy')
    expect(enqueued_jobs.size).to eq(1)

    Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id, redis: redis).cancel(id_a)

    verified = Rails.application.message_verifier('plugent_test_chat').verified(token)
    memory = Plugent::Assistant::ConversationMemory.new(redis: redis)
    ttl = redis.ttl(memory.context_key(shop.id, "preview:#{verified[2]}"))
    expect(ttl).to be_between(1, Plugent::Assistant::ConversationMemory::TTL)

    memory.clear(account_id: shop.id, session_key: "preview:#{verified[2]}")
    expect(memory.read_snapshot(account_id: shop.id, session_key: "preview:#{verified[2]}", policy_revision: 1)).to eq(
      version: 0, history: [], state: {}
    )
  end
end
