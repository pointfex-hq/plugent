# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'Integrated Owner Test Chat multi-profile rehearsal (#68 and #79)', type: :request do
  include PlugentPublication
  self.use_transactional_tests = false

  include ActiveJob::TestHelper

  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let!(:shop) { create(:account, name: 'Phase 2.5 Rehearsal Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let(:control_store) { Plugent::Assistant::LlmControlStore.new }
  let(:base_path) { "/api/v1/accounts/#{shop.id}/plugent/test_chat" }
  let(:turn_keys) { [] }

  let(:profiles_json) do
    JSON.generate([
                    {
                      key: 'economy', provider: 'groq', model: 'openai/gpt-oss-20b',
                      base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_GROQ_KEY',
                      input_rate_usd_per_m: '0.075', output_rate_usd_per_m: '0.30'
                    },
                    {
                      key: 'balanced', provider: 'gemini', model: 'gemini-2.5-flash-lite',
                      base_url: 'https://generativelanguage.googleapis.com/v1beta', credential_alias: 'SYN_GEMINI_KEY',
                      input_rate_usd_per_m: '0.10', output_rate_usd_per_m: '0.40'
                    }
                  ])
  end

  before do
    clean_controls_and_platform
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::BusinessSetting.create!(
        account_id: shop.id, language: 'bn', tone: 'friendly',
        delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 120
      )
      Plugent::CatalogueItem.create!(
        account_id: shop.id, kind: 'product', name: 'Heritage Silk Panjabi', sku: 'REH-101',
        status: 'visible', price_mode: 'fixed', price_bdt: 1850, stock: 5,
        custom_fields: { 'material' => '100% Cotton' }
      )
    end
  end

  before { publish_fixture(shop, owner) }

  after do
    clear_enqueued_jobs
    redis.del(*turn_keys) if turn_keys.any?
    clean_controls_and_platform
    if Account.exists?(shop.id)
      Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
        Plugent::CatalogueVariant.where(account_id: shop.id).delete_all
        Plugent::CatalogueItem.where(account_id: shop.id).delete_all
        Plugent::BusinessSetting.where(account_id: shop.id).delete_all
      end
      owner.account_users.delete_all
      owner.destroy!
      shop.destroy!
    end
  end

  def clean_controls_and_platform
    control_store.with_control_tx do
      Plugent::LlmControlAudit.delete_all
      Plugent::LlmRuntimeControl.delete_all
    end
    ActiveRecord::Base.connection_pool.with_connection do |conn|
      conn.transaction do
        conn.execute("SELECT set_config('plugent.runtime_role', 'assistant', true)")
        conn.execute("SELECT set_config('plugent.account_id', '#{shop.id}', true)")
        conn.execute("SELECT set_config('plugent.actor_id', '', true)")
        Plugent::LlmPlatformBudget.delete_all
      end
    end
  end

  def with_env(overrides)
    previous = overrides.keys.index_with { |k| ENV.fetch(k, nil) }
    overrides.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end

  def extract_grounded_directive(claims)
    quote = Array(claims).find { |claim| claim['kind'] == 'order_quote' }
    return "SUMMARY: #{quote.fetch('ref')} | delivery_eta" if quote

    kinds = %w[price material]
    refs = Array(claims).select { |c| kinds.include?(c['kind']) }.pluck('ref')
    return 'UNAVAILABLE' if refs.empty?

    "GROUNDED: #{refs.join(', ')}"
  end

  def stub_scripted_providers!
    stub_groq_provider!
    stub_gemini_provider!
  end

  def stub_groq_provider!
    groq_round = 0
    stub_request(:post, 'https://api.groq.com/openai/v1/chat/completions').to_return do |req|
      groq_round += 1
      { body: groq_response_payload(JSON.parse(req.body), groq_round).to_json }
    end
  end

  def groq_response_payload(parsed, round)
    if parsed.fetch('messages').last.fetch('role') == 'tool'
      claims = JSON.parse(parsed.fetch('messages').last.fetch('content')).fetch('claims')
      return { choices: [{ finish_reason: 'stop', message: { content: extract_grounded_directive(claims) } }],
               usage: { prompt_tokens: 90, completion_tokens: 25 } }
    end

    text = parsed.fetch('messages').last.fetch('content')
    call = { id: "g#{round}", type: 'function', function: rehearsal_call(text) }
    { choices: [{ finish_reason: 'tool_calls', message: { content: nil, tool_calls: [call] } }],
      usage: { prompt_tokens: 40, completion_tokens: 15 } }
  end

  def stub_gemini_provider!
    stub_request(:post, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent').to_return do |req|
      { body: gemini_response_payload(JSON.parse(req.body)).to_json }
    end
  end

  def gemini_response_payload(parsed)
    last_part = parsed.fetch('contents').last.fetch('parts').first
    if last_part.key?('functionResponse')
      claims = last_part.dig('functionResponse', 'response', 'result', 'claims') ||
               last_part.dig('functionResponse', 'response', 'claims')
      return { candidates: [{ finishReason: 'STOP', content: { parts: [{ text: extract_grounded_directive(claims) }] } }],
               usageMetadata: { promptTokenCount: 90, candidatesTokenCount: 25 } }
    end

    { candidates: [{ finishReason: 'STOP', content: { parts: [
      { functionCall: gemini_rehearsal_call(last_part.fetch('text')) }
    ] } }], usageMetadata: { promptTokenCount: 40, candidatesTokenCount: 15 } }
  end

  def rehearsal_call(text)
    return { name: 'get_product_details', arguments: '{"sku":"REH-101"}' } unless text.include?('kal pabo')

    item_id, variant_id = Plugent::ShopContext.with(account_id: shop.id, actor: owner) do
      item = Plugent::CatalogueItem.find_by!(account_id: shop.id, sku: 'REH-101')
      variant = Plugent::CatalogueVariant.where(catalogue_item_id: item.id).find { |candidate| candidate.options['size'] == 'XL' }
      [item.id, variant.id]
    end
    args = { lines: [{ item_id: item_id, variant_id: variant_id, quantity: 1 }], location: 'Sylhet' }
    { name: 'calculate_quote', arguments: args.to_json }
  end

  def gemini_rehearsal_call(text)
    call = rehearsal_call(text)
    { name: call.fetch(:name), args: JSON.parse(call.fetch(:arguments)) }
  end

  def run_preview_turn(text:)
    turn_id = SecureRandom.uuid
    turn_keys << Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(turn_id)
    headers = owner.create_new_auth_token
    post "#{base_path}/turns", params: { request_id: turn_id, text: text }, headers: headers, as: :json
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob)
    get "#{base_path}/turns/#{turn_id}", headers: headers, as: :json
    response.parsed_body.fetch('data')
  end

  def post_quote_fragment(id, text, **params)
    turn_keys << Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(id)
    post "#{base_path}/turns", params: params.merge(request_id: id, text: text), headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:accepted)
    response.parsed_body.fetch('data')
  end

  def poll_quote_turn(id)
    get "#{base_path}/turns/#{id}", headers: owner.create_new_auth_token, as: :json
    response.parsed_body.fetch('data')
  end

  def corrected_quote_turn(quantity: true)
    previous = "#{quantity ? '1 ta ' : ''}Heritage Silk Panjabi black\nL er dam?"
    first_id = SecureRandom.uuid
    next_id = SecureRandom.uuid
    first = post_quote_fragment(first_id, previous)
    post_quote_fragment(next_id, "na XL\nSylhet e kal pabo?", preview_session_id: first.fetch('preview_session_id'),
                                                              replacement: { turn_id: first_id, previous_text: previous })
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob)
    expect(poll_quote_turn(first_id)).to include('status' => 'superseded')
    [next_id, poll_quote_turn(next_id)]
  end

  def seed_quote_variants
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      item = Plugent::CatalogueItem.find_by!(account_id: shop.id, sku: 'REH-101')
      Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item: item, options: { 'size' => 'L', 'color' => 'Black' }, stock: 3, price_bdt: 1450)
      Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item: item, options: { 'size' => 'XL', 'color' => 'Black' }, stock: 3, price_bdt: 1550)
    end
  end

  def change_stock(variant, stock)
    revision = Plugent::ShopContext.with(account_id: shop.id, actor: owner) { variant.reload.revision }
    patch "/api/v1/accounts/#{shop.id}/plugent/catalogue/#{variant.catalogue_item_id}/variants/#{variant.id}",
          params: { stock: stock, revision: revision, publish: true }, headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
  end

  def report_quote_evidence(turn)
    return unless ENV['PLUGENT_REPORT_REHEARSAL'] == '1'

    trace = turn.fetch('trace')
    estimated = trace.fetch('events').sum { |event| event['estimated_input_tokens'].to_i }
    Rails.logger.info(event: 'plugent_scripted_quote_rehearsal', provider: trace['provider'], estimated_input_tokens: estimated)
    puts JSON.generate(provider: trace['provider'], outcome: turn['outcome'], attempts: trace['attempts'], tool_calls: trace['tool_calls'],
                       milliseconds: trace['duration_ms'], estimated_input_tokens: estimated, scripted_input_tokens: 130,
                       scripted_output_tokens: 40, reserved_micro_bdt: trace['reserved_micro_bdt'])
  end

  it 'accepts only the corrected XL quote after switching profiles and suppresses stale stock', :aggregate_failures do
    variant = seed_quote_variants
    publish_fixture(shop, owner)
    env = { 'PLUGENT_LLM_PROFILES_JSON' => profiles_json, 'SYN_GROQ_KEY' => 'fixture', 'SYN_GEMINI_KEY' => 'fixture' }
    with_env(env) do
      stub_scripted_providers!
      control = Plugent::Assistant::LlmRuntimeControlService.new
      %w[economy balanced].each do |key|
        control.verify_profile!(profile_key: key, actor_id: 1) { |_, router| router.replay_tool_contract? }
        control.activate!(profile_key: key, actor_id: 1, expected_lock_version: control.state.lock_version)
        if key == 'economy'
          _, ambiguous = corrected_quote_turn(quantity: false)
          expect(ambiguous).to include('outcome' => 'safe_fallback', 'reason_code' => 'quote_clarification')
          expect(ambiguous).not_to have_key('quote_preview')
          expect(ambiguous['reply_text']).not_to include('1670.00')
        end
        id, turn = corrected_quote_turn
        report_quote_evidence(turn)
        expect(turn['publication_version']).to be_a(Integer)
        expect(turn['quote_preview']).to include('state' => 'ready', 'total_bdt' => '1670.00')
        expect(turn.dig('quote_preview', 'lines', 0, 'quantity')).to eq(1)
        expect(turn).to include('outcome' => 'answer', 'reply_text' => include('1670.00', 'confirm korte parchi na'))
        expect(turn.dig('trace', 'tool_calls')).to eq(1)
        expect(turn.dig('trace', 'rounds')).to eq(2)
        sid = Rails.application.message_verifier('plugent_test_chat').verify(turn.fetch('preview_session_id')).last
        saved_state = Plugent::Assistant::ConversationMemory.new(redis: redis).read_snapshot(
          account_id: shop.id, session_key: "preview:#{sid}"
        )[:state]
        expect(saved_state.dig('selected_variant', 'id')).to eq(variant.id)

        change_stock(variant, 0)
        stale = poll_quote_turn(id)
        expect(stale).to include('outcome' => 'suppressed', 'reason_code' => 'stale_evidence')
        expect(stale.keys).not_to include('quote_preview', 'publication_version')
        change_stock(variant, 3)
        publish_fixture(shop, owner)
      end
      expect(control.restore_previous!(actor_id: 1, expected_lock_version: control.state.lock_version)[:ok]).to be(true)
    end
  end

  it 'replays identical fictional scenarios across economy, balanced, rollback, and offline outage', :aggregate_failures do
    env = { 'PLUGENT_LLM_PROFILES_JSON' => profiles_json, 'SYN_GROQ_KEY' => 'syn-groq', 'SYN_GEMINI_KEY' => 'syn-gemini' }
    with_env(env) do
      allow_any_instance_of(Plugent::Assistant::ReplyBudget).to receive(:rate).and_return(nil) # rubocop:disable RSpec/AnyInstance
      stub_scripted_providers!
      control = Plugent::Assistant::LlmRuntimeControlService.new
      control.verify_profile!(profile_key: 'economy', actor_id: 1) { |_p, _r| true }
      control.verify_profile!(profile_key: 'balanced', actor_id: 1) { |_p, _r| true }

      control.activate!(profile_key: 'economy', actor_id: 1, expected_lock_version: control.state.lock_version) { 0 }
      eco_turn = run_preview_turn(text: 'REH-101 er dam ar material ki?')
      expect(eco_turn).to include('outcome' => 'answer')
      expect(eco_turn['reply_text']).to include('1850', '100% Cotton')
      expect(eco_turn.dig('trace', 'provider')).to eq('groq')

      control.activate!(profile_key: 'balanced', actor_id: 1, expected_lock_version: control.state.lock_version) { 0 }
      bal_turn = run_preview_turn(text: 'REH-101-এর দাম ও কাপড় কী?')
      expect(bal_turn).to include('outcome' => 'answer')
      expect(bal_turn['reply_text']).to include('1850', '100% Cotton')
      expect(bal_turn.dig('trace', 'provider')).to eq('gemini')

      control.restore_previous!(actor_id: 1, expected_lock_version: control.state.lock_version) { 0 }
      rb_turn = run_preview_turn(text: 'What is the price and material of REH-101?')
      expect(rb_turn).to include('outcome' => 'answer')
      expect(rb_turn.dig('trace', 'provider')).to eq('groq')

      control.pause!(actor_id: 1, expected_lock_version: control.state.lock_version)
      offline_turn = run_preview_turn(text: 'Price of REH-101?')
      expect(offline_turn).to include('outcome' => 'answer', 'reason_code' => 'offline_verified_answer')
      expect(offline_turn.dig('trace', 'rounds')).to eq(0)

      bargain_turn = run_preview_turn(text: 'last price?')
      expect(bargain_turn).to include('outcome' => 'safe_fallback', 'reason_code' => 'provider_paused')

      get "#{base_path}/usage", headers: owner.create_new_auth_token, as: :json
      usage = response.parsed_body.fetch('data')
      expect(usage['model_reserved_micro_bdt']).to be > 0
      expect(usage['model_settled_micro_bdt']).to eq(usage['model_reserved_micro_bdt'])
    end
  end
end
