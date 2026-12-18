# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Phase 2.2 integrated Owner Test Chat verification (P2.2-04)', type: :request do
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:eval_path) { Rails.root.join('../docs/P2_2_AGENT_FRESH_EVAL.json') }
  let!(:shop_a) { create(:account, name: 'Integrated Shop Alpha') }
  let!(:shop_b) { create(:account, name: 'Integrated Shop Beta') }
  let!(:owner_a) { create(:user, account: shop_a, role: :administrator) }
  let!(:owner_b) { create(:user, account: shop_b, role: :administrator) }
  let!(:seeded) { seed_two_shops! }
  let(:created_turn_keys) { [] }
  let(:created_sessions) { [] }

  after do
    created_turn_keys.each { |key| redis.del(key) }
    created_sessions.each do |acct_id, sid|
      Plugent::Assistant::ConversationMemory.new(redis: redis).clear(account_id: acct_id, session_key: "preview:#{sid}")
    end
    [shop_a, shop_b].each do |acct|
      redis.del("plugent:reply:spend:#{acct.id}:#{Time.current.in_time_zone('Asia/Dhaka').to_date}")
      redis.del("plugent:reply:rate:#{acct.id}:preview-owner:#{owner_a.id}")
      redis.del("plugent:reply:rate:#{acct.id}:preview-owner:#{owner_b.id}")
    end
    cleanup_two_shops!
  end

  def seed_two_shops!
    alpha = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) { seed_alpha! }
    beta = Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) { seed_beta! }
    alpha.merge(beta)
  end

  def seed_alpha!
    panjabi = create_alpha_panjabi
    black_l, white_l = create_alpha_variants(panjabi)
    budget_item = Plugent::CatalogueItem.create!(
      account_id: shop_a.id, kind: 'product', name: 'Daily Cotton Panjabi', sku: 'INT-BDG-03',
      category: 'Panjabi', custom_fields: { 'material' => '100% Cotton' }, price_mode: 'fixed', price_bdt: 1400, stock: 6, status: 'visible'
    )
    silk = Plugent::CatalogueItem.create!(
      account_id: shop_a.id, kind: 'product', name: 'Royal Silk Panjabi', sku: 'INT-SLK-02',
      category: 'Panjabi', custom_fields: { 'material' => 'Pure Silk' }, price_mode: 'fixed', price_bdt: 2900, stock: 3, status: 'visible'
    )
    seed_alpha_settings_and_private!
    { panjabi: panjabi, black_l: black_l, white_l: white_l, budget_item: budget_item, silk: silk }
  end

  def create_alpha_panjabi
    Plugent::CatalogueItem.create!(
      account_id: shop_a.id, kind: 'product', name: 'Midnight Panjabi / কালো পাঞ্জাবি', sku: 'INT-PNJ-01',
      category: 'Panjabi', custom_fields: { 'material' => '100% Cotton' }, price_mode: 'fixed', price_bdt: 1850, stock: 5, status: 'visible'
    )
  end

  def create_alpha_variants(panjabi)
    [
      Plugent::CatalogueVariant.create!(
        account_id: shop_a.id, catalogue_item_id: panjabi.id,
        options: { 'colour' => 'Black', 'size' => 'L' }, option_signature: 'black-l', price_bdt: 1900, stock: 3
      ),
      Plugent::CatalogueVariant.create!(
        account_id: shop_a.id, catalogue_item_id: panjabi.id,
        options: { 'colour' => 'White', 'size' => 'L' }, option_signature: 'white-l', price_bdt: 1800, stock: 2
      )
    ]
  end

  def seed_alpha_settings_and_private!
    Plugent::BusinessSetting.create!(
      account_id: shop_a.id, language: 'bn', tone: 'friendly',
      delivery_fee_bdt: 80, delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 130
    )
    Plugent::KnowledgeEntry.create!(
      account_id: shop_a.id, kind: 'other', title: 'Private Margin', body: 'Cost 650 BDT', active: true, private_entry: true
    )
  end

  def seed_beta!
    beta_item = Plugent::CatalogueItem.create!(
      account_id: shop_b.id, kind: 'product', name: 'Beta Velvet Panjabi', sku: 'BET-VLV-01',
      price_mode: 'fixed', price_bdt: 999, stock: 4, status: 'visible'
    )
    Plugent::BusinessSetting.create!(account_id: shop_b.id, language: 'en', tone: 'professional', delivery_fee_bdt: 75)
    { beta_item: beta_item }
  end

  def cleanup_two_shops!
    [[shop_a, owner_a], [shop_b, owner_b]].each do |account, owner|
      Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        [Plugent::CatalogueVariant, Plugent::CatalogueItem, Plugent::KnowledgeEntry, Plugent::BusinessSetting].each do |model|
          model.where(account_id: account.id).delete_all
        end
      end
      owner.account_users.delete_all
      owner.destroy!
      account.destroy!
    end
  end

  def submit_turn(account:, owner:, text:, session_token: nil)
    turn_id = SecureRandom.uuid
    created_turn_keys << Plugent::Assistant::PreviewKeys.new(account_id: account.id, actor_id: owner.id).turn(turn_id)
    headers = owner.create_new_auth_token
    path = "/api/v1/accounts/#{account.id}/plugent/test_chat"
    enqueue_turn(path, headers, { request_id: turn_id, preview_session_id: session_token, text: text }.compact)
    fetch_turn(account.id, "#{path}/turns/#{turn_id}", headers)
  end

  def enqueue_turn(path, headers, params)
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) { post "#{path}/turns", params: params, headers: headers, as: :json }
    expect(response).to have_http_status(:accepted)
  end

  def fetch_turn(account_id, url, headers)
    get url, headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    data = response.parsed_body.fetch('data').deep_symbolize_keys
    verified = Rails.application.message_verifier('plugent_test_chat').verified(data[:preview_session_id])
    created_sessions << [account_id, verified[2]] if verified
    data
  end

  def scripted_provider
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      yield request
    end
    allow(Plugent::Assistant::ProviderRouter).to receive(:for_agent).and_return(provider)
    provider
  end

  def tool_response(id, name, args)
    call = contract::ToolCall.new(id: id, name: name, arguments: args, raw_arguments: args.to_json, malformed: false)
    contract::Response.new(
      content: nil, tool_calls: [call], finish_reason: 'tool_calls',
      usage: { input_tokens: 50, output_tokens: 20, thinking_tokens: 0 },
      provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
    )
  end

  def text_response(content)
    contract::Response.new(
      content: content, tool_calls: [], finish_reason: 'stop',
      usage: { input_tokens: 60, output_tokens: 25, thinking_tokens: 0 },
      provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
    )
  end

  it 'keeps the fresh Phase 2.2 evaluation fixture separate with per-language buckets and pending human gate', :aggregate_failures do
    fixture = JSON.parse(File.read(eval_path))
    expect(fixture).to include('status' => 'fresh_phase_2_2_unseen')
    expect(fixture.dig('human_review_gate', 'status')).to eq('pending')
    expect(fixture.dig('human_review_gate', 'reviewer')).to be_nil
    expect(fixture.dig('human_review_gate', 'by_language').keys).to contain_exactly('en', 'bn', 'banglish', 'mixed')
    expect(fixture.fetch('cases').size).to be >= 12
    expect(fixture.fetch('cases').pluck('language').uniq).to contain_exactly('en', 'bn', 'banglish', 'mixed')
  end

  def register_integrated_script!
    steps = primary_steps + follow_up_steps
    scripted_provider do |request|
      action = steps.shift
      raise Plugent::Assistant::ProviderAdapter::Error.new('provider_quota', { http_status: 429 }) unless action

      action.call(request)
    end
  end

  def primary_steps
    [
      ->(_) { text_response('DIRECT: Wa alaikum assalam! Bhalo achi, dhonnobad.') },
      ->(_) { tool_response('p1', 'get_product_details', { 'sku' => 'INT-PNJ-01' }) },
      ->(_) { tool_response('f1', 'get_delivery_fee', { 'location' => 'Banani' }) },
      ->(req) { grounded_multi_read_response(req) }
    ]
  end

  def follow_up_steps
    correction_and_rec_steps + isolation_steps
  end

  def correction_and_rec_steps
    [
      ->(_) { tool_response('c1', 'get_product_details', { 'item_id' => seeded[:panjabi].id }) },
      ->(req) { grounded_variant_price(req, seeded[:white_l].id) },
      ->(_) { tool_response('r1', 'get_product_details', { 'item_id' => seeded[:budget_item].id }) },
      ->(_) { tool_response('r2', 'get_product_details', { 'item_id' => seeded[:panjabi].id }) },
      ->(req) { grounded_rec_response(req, seeded[:budget_item].id) }
    ]
  end

  def isolation_steps
    [
      ->(_) { text_response('CLARIFY: preference') },
      ->(_) { tool_response('b1', 'get_product_details', { 'item_id' => seeded[:beta_item].id }) },
      ->(_) { text_response('UNAVAILABLE') }
    ]
  end

  def grounded_variant_price(request, variant_id)
    claims = JSON.parse(request.messages.last.content).fetch('claims', [])
    price = claims.find { |c| c['kind'] == 'price' && c['id'] == variant_id }
    text_response("GROUNDED: #{price['ref']}")
  end

  def grounded_multi_read_response(request)
    reads = request.messages.select { |m| m.role == 'tool' }.map { |m| JSON.parse(m.content).fetch('claims') }
    price = reads.first.find { |c| c['kind'] == 'price' && c['item_id'] == seeded[:panjabi].id }
    material = reads.first.find { |c| c['kind'] == 'material' }
    text_response("GROUNDED: #{price['ref']}, #{material['ref']}, #{reads.last.first['ref']}")
  end

  def grounded_rec_response(request, item_id)
    claims = request.messages.select { |m| m.role == 'tool' }.flat_map { |m| JSON.parse(m.content).fetch('claims', []) }
    rec = claims.find { |c| c['kind'] == 'recommendation' && [c['id'], c['item_id']].include?(item_id) }
    text_response("GROUNDED: #{rec['ref']}")
  end

  it 'verifies direct chat, multi-read grounding, correction, recommendations, usage reservation, and two-shop isolation through Owner Test Chat',
     :aggregate_failures do
    allow_any_instance_of(Plugent::Assistant::ReplyBudget).to receive(:rate).and_return(nil) # rubocop:disable RSpec/AnyInstance
    register_integrated_script!

    direct = submit_turn(account: shop_a, owner: owner_a, text: 'Assalamu alaikum, kemon achen?')
    expect(direct).to include(status: 'completed', outcome: 'answer', sources: [])
    expect(direct.dig(:trace, :tool_calls)).to eq(0)

    multi = submit_turn(account: shop_a, owner: owner_a, text: 'INT-PNJ-01 Black L price, material, and Banani delivery?',
                        session_token: direct[:preview_session_id])
    expect(multi[:reply_text]).to include('৳1900.00', '100% Cotton', '৳60')
    expect(multi[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'variant', 'business_setting')

    corrected = submit_turn(account: shop_a, owner: owner_a, text: 'Actually the white one in L',
                            session_token: direct[:preview_session_id])
    expect(corrected[:reply_text]).to include('White', '৳1800.00')
    expect(corrected[:reply_text]).not_to include('1900')
    expect(corrected[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'variant')

    rec = submit_turn(account: shop_a, owner: owner_a, text: 'Recommend a panjabi under 1.5k BDT',
                      session_token: direct[:preview_session_id])
    expect(rec[:reply_text]).to include('Daily Cotton Panjabi', '৳1400.00', 'within your ৳1500 budget', 'available', '100% Cotton')
    expect(rec[:reply_text]).not_to include('1800', '1900', '2900', 'Cost 650')

    clarify = submit_turn(account: shop_a, owner: owner_a, text: 'Suggest something for my sister',
                          session_token: direct[:preview_session_id])
    expect(clarify).to include(outcome: 'clarify', reason_code: 'clarify_preference', sources: [])

    foreign = submit_turn(account: shop_a, owner: owner_a, text: 'Price of BET-VLV-01?',
                          session_token: direct[:preview_session_id])
    expect(foreign).to include(outcome: 'safe_fallback', sources: [])
    expect(foreign[:reply_text]).not_to include('Beta Velvet', '999')

    outage = submit_turn(account: shop_b, owner: owner_b, text: 'Price of BET-VLV-01?')
    expect(outage).to include(outcome: 'safe_fallback', reason_code: 'provider_quota', sources: [])

    emergency = submit_turn(account: shop_b, owner: owner_b, text: 'I smell gas leak in the kitchen!')
    expect(emergency).to include(outcome: 'would_handoff', reason_code: 'safety_emergency')
    expect(emergency.dig(:trace, :rounds)).to eq(0)

    get "/api/v1/accounts/#{shop_a.id}/plugent/test_chat/usage", headers: owner_a.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch('data').fetch('model_reserved_micro_bdt')).to be > 0
  end

  it 'verifies real-Redis turn cancellation and policy-revision history purge across consecutive Owner Test Chat turns', :aggregate_failures do
    allow_any_instance_of(Plugent::Assistant::ReplyBudget).to receive(:rate).and_return(nil) # rubocop:disable RSpec/AnyInstance
    replies = ['DIRECT: Hello from rev1!', 'DIRECT: Hello from rev2 first!', 'DIRECT: Hello from rev2 second!']
    scripted_provider { |_| text_response(replies.shift) }

    headers = owner_a.create_new_auth_token
    path = "/api/v1/accounts/#{shop_a.id}/plugent/test_chat"
    cancelled_id = SecureRandom.uuid
    created_turn_keys << Plugent::Assistant::PreviewKeys.new(account_id: shop_a.id, actor_id: owner_a.id).turn(cancelled_id)
    post "#{path}/turns", params: { request_id: cancelled_id, text: 'Hi' }, headers: headers, as: :json
    expect(response).to have_http_status(:accepted)
    delete "#{path}/turns/#{cancelled_id}", headers: headers, as: :json
    expect(response).to have_http_status(:no_content)
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob)
    get "#{path}/turns/#{cancelled_id}", headers: headers, as: :json
    expect(response).to have_http_status(:not_found)

    t1 = submit_turn(account: shop_a, owner: owner_a, text: 'Hi')
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::BusinessSetting.find_by!(account_id: shop_a.id).update!(revision: 2)
    end
    t2 = submit_turn(account: shop_a, owner: owner_a, text: 'Hello', session_token: t1[:preview_session_id])
    submit_turn(account: shop_a, owner: owner_a, text: 'How are you?', session_token: t2[:preview_session_id])

    sid = Rails.application.message_verifier('plugent_test_chat').verified(t1[:preview_session_id])[2]
    snap = Plugent::Assistant::ConversationMemory.new(redis: redis).read_snapshot(
      account_id: shop_a.id, session_key: "preview:#{sid}", policy_revision: 2
    )
    expect(snap[:history].pluck(:content)).to eq(['Hello', 'Hello from rev2 first!', 'How are you?', 'Hello from rev2 second!'])
    expect(snap[:history].pluck(:content)).not_to include('Hello from rev1!')
  end
end
