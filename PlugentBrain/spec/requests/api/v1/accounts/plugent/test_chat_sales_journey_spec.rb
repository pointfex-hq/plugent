# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'Complex sales conversations in one Owner Test Chat session', type: :request do
  include PlugentPublication
  include ActiveJob::TestHelper
  self.use_transactional_tests = false
  manifest_path = Rails.root.join('../tools/agent/sales_conversation_cases.json')
  manifest_path = Pathname.new('/tools/agent/sales_conversation_cases.json') unless manifest_path.exist?
  manifest = JSON.parse(manifest_path.read)

  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL'), password: ENV['REDIS_PASSWORD'].presence) }
  let!(:shop) { create(:account, name: 'Fictional Gift Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }
  let(:steps) { [] }
  let(:requests) { [] }
  let(:turn_ids) { [] }
  let(:provider) { instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'scripted-sales') }

  before do
    @case = manifest.fetch('cases').find { |row| RSpec.current_example.description.include?(row.fetch('id')) }
    raise 'unmapped_sales_journey' unless @case

    @journey_rows = []
    @journey_sessions = []
    @items = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::BusinessSetting.create!(account_id: shop.id, language: 'en', tone: 'friendly',
        delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 120)
      [['Reed Gift Tray', 'AB-1', 950, 'Reed'], ['Cotton Gift Bag', 'GF-2', 600, 'Cotton']].map do |name, sku, price, material|
        Plugent::CatalogueItem.create!(account_id: shop.id, name: name, sku: sku, price_mode: 'fixed', price_bdt: price,
          status: 'visible', kind: 'product', category: 'Gifts', stock: 20, custom_fields: { 'material' => material })
      end
    end
    publish_fixture(shop, owner)
    allow(Plugent::Assistant::ProviderRouter).to receive(:for_agent).and_return(provider)
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(1))
      requests << request
      raise 'unexpected_scripted_provider_attempt' if steps.empty?

      steps.shift.call(request)
    end
  end

  after do
    clear_enqueued_jobs
    keys = Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id)
    turn_ids.each { |id| redis.del(keys.turn(id)) }
    Plugent::Assistant::ConversationMemory.new(redis: redis).clear(account_id: shop.id, session_key: "preview:#{@session_id}") if @session_id
    redis.del(rate_key)
    Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueVariant.where(account_id: shop.id).delete_all
      Plugent::CatalogueItem.where(account_id: shop.id).delete_all
      Plugent::BusinessSetting.where(account_id: shop.id).delete_all
    end
    shop.account_users.delete_all
    shop.destroy!
    owner.destroy!
    if RSpec.current_example.exception.nil?
      expect(@journey_rows.length).to eq(@case.fetch('buyer_turns'))
      expect(@journey_sessions.uniq.length).to eq(1)
    end
    report_journey(manifest_path)
  end

  def report_journey(manifest_path)
    path = ENV['PLUGENT_SALES_JOURNEY_REPORT']
    return unless path&.start_with?('/tmp/')

    File.open(path, 'a') do |file|
      file.puts JSON.generate(case_id: @case.fetch('id'), result: RSpec.current_example.exception.nil? ? 'passed' : 'failed',
        corpus_sha256: Digest::SHA256.file(manifest_path).hexdigest,
        test_sha256: Digest::SHA256.file(__FILE__).hexdigest, session_count: @journey_sessions.uniq.length,
        provider: 'scripted-no-network', tokens: nil, turns: @journey_rows)
    end
  end

  def rate_key
    "plugent:reply:rate:#{shop.id}:#{Digest::SHA256.hexdigest("preview-owner:#{owner.id}")}"
  end

  def response_for(content: nil, calls: [])
    contract::Response.new(content: content, tool_calls: calls, finish_reason: calls.any? ? 'tool_calls' : 'stop',
      usage: { input_tokens: 30, output_tokens: 12, thinking_tokens: 0 }, provider: 'openai_compatible',
      model: 'scripted-sales', model_version: 'scripted-sales-v1', telemetry: {})
  end

  def read(name, arguments)
    ->(_request) { response_for(calls: [contract::ToolCall.new(SecureRandom.hex(4), name, arguments, arguments.to_json, false)]) }
  end

  def finish(kind, ids: nil)
    lambda do |request|
      claims = request.messages.select { |message| message.role == 'tool' }.flat_map do |message|
        Array(JSON.parse(message.content)['claims'])
      end
      chosen = claims.select { |claim| claim['kind'] == kind && (!ids || ids.include?(claim['id'])) }
      response_for(content: { mode: 'grounded', parts: chosen.map { |claim| { ref: claim.fetch('ref') } } }.to_json)
    end
  end

  def detail(item, kind = 'price')
    [read('get_product_details', { 'item_id' => item.id }), finish(kind, ids: [item.id])]
  end

  def quote(lines, location)
    [read('calculate_quote', { 'lines' => lines.map { |item, quantity, variant| { 'item_id' => item.id, 'quantity' => quantity,
                                                                             'variant_id' => variant&.id }.compact },
                              'location' => location }), finish('order_quote')]
  end

  def uncertain
    ->(_request) { response_for(content: { mode: 'unavailable', text: 'I cannot confirm that.' }.to_json) }
  end

  def say(text, script, outcome: 'answer', after_minute: false)
    # Simulate expiry of this fixture's preview-rate window between buyer batches.
    # Separate rate-limit specs retain the real five-turn guard; no app limit is changed.
    redis.del(rate_key) if after_minute
    steps.concat(script)
    initial_attempts = requests.length
    id = SecureRandom.uuid
    turn_ids << id
    headers = owner.create_new_auth_token
    path = "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns"
    perform_enqueued_jobs(only: Plugent::PreviewTurnJob) do
      post path, params: { request_id: id, preview_session_id: @session, text: text }, headers: headers, as: :json
    end
    expect(response).to have_http_status(:accepted)
    get "#{path}/#{id}", headers: headers, as: :json
    expect(response).to have_http_status(:ok)
    row = response.parsed_body.fetch('data')
    @session = row.fetch('preview_session_id')
    @session_id = Rails.application.message_verifier('plugent_test_chat').verify(@session).last
    @journey_sessions << @session_id
    snapshot = state
    @journey_rows << { sequence: row['sequence'], expected_outcome: outcome, outcome: row['outcome'], reason: row['reason_code'],
      language: row['language'], model_attempts: requests.length - initial_attempts, accepted_version: snapshot[:version],
      selected_item_id: snapshot[:state].dig('selected_item', 'id'), selected_variant_id: snapshot[:state].dig('selected_variant', 'id'),
      cart: snapshot[:state]['cart'], suspended_cart: snapshot[:state]['suspended_cart'], pending_subject: snapshot[:state]['pending_subject'],
      pending_question: snapshot[:state]['pending_clarification'], locality: snapshot[:state]['delivery_location'],
      budget: snapshot[:state]['budget'], accepted_history_messages: snapshot[:history].length }
    expect(row).to include('status' => 'completed', 'outcome' => outcome), "#{text}: #{row.slice('status', 'outcome', 'reason_code')}"
    expect(steps).to be_empty
    row
  end

  def state
    Plugent::Assistant::ConversationMemory.new(redis: redis).read_snapshot(account_id: shop.id, session_key: "preview:#{@session_id}")
  end

  def show_two
    first, second = @items
    script = [read('get_product_details', { 'item_id' => first.id }), read('get_product_details', { 'item_id' => second.id }), finish('price')]
    row = say('Show me two birthday gift options with prices.', script)
    expect(row.fetch('reply_text')).to include(first.name, second.name)
    expect(state[:state]['selected_item']).to be_nil
  end

  it 'SALES-J01 keeps one conversation through choice, quantity, destination, add-on, timeout and recovery' do
    first, second = @items
    show_two
    say('The second one, please. What is it made of?', detail(second, 'material'))
    expect(state[:state].dig('selected_item', 'id')).to eq(second.id)
    expect(say('ওইটার দুইটা, ডেলিভারি সিলেট। মোট?', quote([[second, 2]], 'সিলেট')).fetch('reply_text')).to include('1320.00')
    expect(say('Actually deliver to Banani', quote([[second, 2]], 'Banani')).fetch('reply_text')).to include('1260.00')
    expect(say('Make it three pieces', quote([[second, 3]], 'Banani')).fetch('reply_text')).to include('1860.00')
    expect(say('Add one AB-1 as well', quote([[second, 3], [first, 1]], 'Banani'), after_minute: true).fetch('reply_text')).to include('2810.00')
    expect(say('Make AB-1 two pieces', quote([[second, 3], [first, 2]], 'Banani')).fetch('reply_text')).to include('3760.00')
    accepted = state
    timeout = ->(_) { raise Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout') }
    failed = say('Can you gift wrap both?', [timeout], outcome: 'safe_fallback')
    expect(failed['reply_text']).not_to match(/owner|notified|reserved|order placed/i)
    expect(state).to eq(accepted)
    expect(say('Total again?', quote([[second, 3], [first, 2]], 'Banani')).fetch('reply_text')).to include('3760.00')
    expect(say('Actually Sylhet', quote([[second, 3], [first, 2]], 'Sylhet')).fetch('reply_text')).to include('3820.00')
    expect(state[:state]['cart']).to eq([{ 'item_id' => second.id, 'quantity' => 3 }, { 'item_id' => first.id, 'quantity' => 2 }])
    expect(state[:state]['delivery_location']).to eq('sylhet')
    expect(state[:history].length).to be <= 12
    expect(state[:history].first[:role]).to eq('user')
  end

  it 'SALES-J02 rejects the first product when the buyer chose the second displayed product' do
    first, = @items
    show_two
    script = [read('get_product_details', { 'item_id' => first.id }), finish('material', ids: [first.id]),
              ->(_request) { response_for(content: { mode: 'unavailable', text: 'I cannot confirm that.' }.to_json) }]
    row = say('The second one, please. What is it made of?', script, outcome: 'safe_fallback')
    expect(row['reply_text']).not_to include('Reed')
    expect(state[:state]['selected_item']).to be_nil
  end

  it 'SALES-J03 preserves colour/size corrections and the last accepted quantity when stock rejects an increase' do
    item = @items.first
    small, large = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      [['L', 1000, 5], ['XL', 1200, 2]].map do |size, price, stock|
        Plugent::CatalogueVariant.create!(account_id: shop.id, catalogue_item_id: item.id, price_bdt: price,
                                          stock: stock, options: { 'colour' => 'Black', 'size' => size })
      end
    end
    publish_fixture(shop, owner)
    say('AB-1 Black L price?', [read('get_product_details', { 'item_id' => item.id, 'variant_query' => 'Black L' }), finish('price', ids: [small.id])])
    say('No, Black XL instead', [read('get_product_details', { 'item_id' => item.id, 'variant_query' => 'Black XL' }), finish('price', ids: [large.id])])
    expect(state[:state].dig('selected_variant', 'id')).to eq(large.id)
    expect(say('Two of it to Sylhet total?', quote([[item, 2, large]], 'Sylhet')).fetch('reply_text')).to include('2520.00')
    before_rejection = state
    script = quote([[item, 3, large]], 'Sylhet').take(1) + [uncertain]
    say('Actually three pieces', script, outcome: 'safe_fallback')
    expect(state).to eq(before_rejection)
    expect(say('Keep two, Banani instead', quote([[item, 2, large]], 'Banani')).fetch('reply_text')).to include('2460.00')
    expect(state[:state]['cart']).to eq([{ 'item_id' => item.id, 'variant_id' => large.id, 'quantity' => 2 }])
  end

  it 'SALES-J04 suspends an old subject on an unresolved switch and resolves the new subject after publication' do
    first = @items.first
    say('AB-1 price?', [finish('price', ids: [first.id])])
    say('Actually ZZ-404 price?', [uncertain], outcome: 'safe_fallback')
    expect(state[:state]).not_to have_key('selected_item')
    expect(state[:state]).not_to have_key('cart')
    expect(state[:state].dig('pending_subject', 'sku')).to eq('zz-404')
    timeout = ->(_) { raise Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout') }
    row = say('Stock?', [timeout], outcome: 'safe_fallback')
    expect(row['reply_text']).not_to include(first.name, '950')
    new_item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, name: 'New Gift Box', sku: 'ZZ-404', price_mode: 'fixed',
                                     price_bdt: 700, stock: 4, status: 'visible', kind: 'product')
    end
    publish_fixture(shop, owner)
    result = say('Any stock now?', [finish('availability', ids: [new_item.id])])
    expect(result['reply_text']).to include(new_item.name)
    expect(result['reply_text']).not_to include(first.name)
    expect(state[:state].dig('selected_item', 'id')).to eq(new_item.id)
    expect(state[:state]).not_to have_key('pending_subject')
  end

  it 'SALES-J05 pauses for a person, resumes only the current handoff and stops selling when the buyer declines' do
    person = say('I want to speak to a human', [], outcome: 'would_handoff')
    say('GF-2 price?', [], outcome: 'suppressed')
    post "/api/v1/accounts/#{shop.id}/plugent/test_chat/resume",
         params: { preview_session_id: @session, handoff_turn_id: person.fetch('turn_id') },
         headers: owner.create_new_auth_token, as: :json
    expect(response).to have_http_status(:no_content)
    say('GF-2 price?', [finish('price', ids: [@items.last.id])])
    ended = ->(_) { response_for(content: { mode: 'end_shopping', text: 'Of course. Thanks for visiting.' }.to_json) }
    say('No thanks. Stop shopping.', [ended])
    expect(state[:state]).not_to have_key('selected_item')
    expect(state[:state]).not_to have_key('cart')
    clarify = ->(_) { response_for(content: { mode: 'clarify', question: 'item', text: 'Which product do you mean?' }.to_json) }
    say('How much for two?', [clarify], outcome: 'clarify')
    expect(state[:state]).not_to have_key('selected_item')
  end

  it 'SALES-J06 clears competing areas, gives a supported subtotal and waits for one explicit destination' do
    item = @items.last
    expect(say('Two GF-2 to Sylhet total?', quote([[item, 2]], 'Sylhet'))['reply_text']).to include('1320.00')
    clarify = ->(_) { response_for(content: { mode: 'clarify', question: 'location', text: 'Which delivery area should I use?' }.to_json) }
    say('Actually Banani or Sylhet?', quote([[item, 2]], 'Banani').take(1) + [clarify], outcome: 'clarify')
    expect(state[:state]).not_to have_key('delivery_location')
    expect(state[:state]['pending_clarification']).to eq('location')
    subtotal = say('What is the subtotal for those two?', quote([[item, 2]], nil))
    expect(subtotal['reply_text']).to include('1200.00')
    expect(subtotal['reply_text']).not_to include('1320.00', '1260.00')
    expect(state[:state]['pending_clarification']).to eq('location')
    expect(say('Banani', quote([[item, 2]], 'Banani'))['reply_text']).to include('1260.00')
    expect(state[:state]['pending_clarification']).to be_nil
    expect(state[:state]['delivery_location']).to eq('banani')
  end

  it 'SALES-J07 remembers an offered budget, rejects an over-budget fit and applies an explicit new budget' do
    preference = ->(_) { response_for(content: { mode: 'clarify', question: 'preference', text: 'What kind of gift would you prefer?' }.to_json) }
    say('Budget 700', [preference], outcome: 'clarify')
    expect(state[:state].dig('budget', 'amount_bdt')).to eq(700)
    item = @items.first
    row = say('Recommend another option', detail(item, 'recommendation') + [uncertain], outcome: 'safe_fallback')
    expect(row['reply_text']).not_to match(/within.*budget|Recommended fit/i)
    expect(state[:state].dig('budget', 'amount_bdt')).to eq(700)
    say('Budget 1200', [preference], outcome: 'clarify')
    allowed = say('Recommend another option', detail(item, 'recommendation'))
    expect(allowed['reply_text']).to include(item.name, '950.00', 'item price')
    expect(state[:state].dig('budget', 'amount_bdt')).to eq(1200)
    expect(state[:state]).not_to have_key('cart')
  end

  it 'SALES-J08 rejects a price changed during generation and never lets an old replay erase the newer accepted cart' do
    item = @items.last
    first = say('Two GF-2 to Sylhet total?', quote([[item, 2]], 'Sylhet'))
    accepted = state
    stale = quote([[item, 3]], 'Sylhet').take(1)
    stale << lambda do |request|
      Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) { item.update!(price_bdt: 650) }
      publish_fixture(shop, owner)
      finish('order_quote').call(request)
    end
    rejected = say('Make it three pieces', stale, outcome: 'safe_fallback')
    expect(rejected['reason_code']).to eq('stale_evidence')
    expect(state).to eq(accepted)
    expect(say('Keep two, total again?', quote([[item, 2]], 'Sylhet'))['reply_text']).to include('1420.00')
    newer = state
    get "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns/#{first.fetch('turn_id')}", headers: owner.create_new_auth_token, as: :json
    expect(response.parsed_body.fetch('data')).to include('outcome' => 'suppressed', 'reply_text' => nil, 'reason_code' => 'stale_evidence')
    expect(state).to eq(newer)
  end

  it 'SALES-J09 rejects a verified calculator result for the wrong product on a pronoun follow-up' do
    first, second = @items
    show_two
    say('The second one, please. What is it made of?', detail(second, 'material'))
    accepted = state
    wrong = say('Two of it to Sylhet total?', quote([[first, 2]], 'Sylhet') + [uncertain], outcome: 'safe_fallback')
    expect(wrong['reply_text']).not_to include('2020.00')
    expect(state).to eq(accepted)
    expect(say('Two GF-2 to Sylhet total?', quote([[second, 2]], 'Sylhet'))['reply_text']).to include('1320.00')
  end

  it 'SALES-J10 retains explicit buyer intent across an outage without reusing or replacing a suspended cart' do
    item = @items.last
    say('Two GF-2 to Sylhet total?', quote([[item, 2]], 'Sylhet'))
    prior_cart = state[:state]['cart']
    timeout = ->(_) { raise Plugent::Assistant::ProviderAdapter::Error.new('provider_timeout') }
    retry_reply = say('Actually ZZ-404 price?', [timeout], outcome: 'safe_fallback')
    expect(retry_reply['reason_code']).to eq('provider_timeout')
    expect(state[:state]['suspended_cart']).to eq(prior_cart)
    expect(state[:state]).not_to have_key('cart')
    expect(state[:state].dig('pending_subject', 'sku')).to eq('zz-404')
    unknown = say('Is it available?', [uncertain], outcome: 'safe_fallback')
    expect(unknown['reply_text']).not_to include(item.name, 'in stock')
    new_item = Plugent::ShopContext.with(account_id: shop.id, actor: owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: shop.id, name: 'New Gift Box', sku: 'ZZ-404', price_mode: 'fixed',
                                     price_bdt: 700, stock: 4, status: 'visible', kind: 'product')
    end
    publish_fixture(shop, owner)
    allow(provider).to receive(:configured?).and_return(false)
    recovered = say('price?', [])
    expect(recovered['reply_text']).to include(new_item.name, '700.00')
    expect(recovered['reason_code']).to eq('offline_verified_answer')
    expect(state[:state].dig('selected_item', 'sku')).to eq('ZZ-404')
    expect(state[:state]['suspended_cart']).to eq(prior_cart)
    expect(state[:state]).not_to have_key('cart')
  end

  it 'SALES-J11 rejects another product on a bare pronoun follow-up and still answers the selected product' do
    first, second = @items
    say('AB-1 price?', [finish('price', ids: [first.id])])
    accepted = state
    wrong = say('What is it made of?', detail(second, 'material') + [uncertain], outcome: 'safe_fallback')
    expect(wrong['reply_text']).not_to include('Cotton')
    expect(state).to eq(accepted)
    correct = say('What is it made of?', detail(first, 'material'))
    expect(correct['reply_text']).to include('Reed')
    expect(state[:state].dig('selected_item', 'id')).to eq(first.id)
  end
end
