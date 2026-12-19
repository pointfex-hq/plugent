# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe 'Phase 2.1 agent end-to-end integration (P2.1-08)', type: :model do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:contract) { Plugent::Assistant::ProviderContract }
  let(:connection) { ActiveRecord::Base.connection }
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:memory) { Plugent::Assistant::ConversationMemory.new(redis: redis, ttl: 120, max_messages: 12) }
  let(:budget) { Plugent::Assistant::ReplyBudget.new(redis: redis) }
  let(:role_name) { 'plugent_p21_e2e_rls_role' }
  let(:runtime_sql_path) { Rails.root.join('../ops/local/phase1-runtime.sql') }
  let(:session_key) { "preview:#{SecureRandom.uuid}" }

  let!(:shop_a) { create(:account, name: 'Shop Alpha') }
  let!(:shop_b) { create(:account, name: 'Shop Beta') }
  let!(:owner_a) { create(:user, account: shop_a, role: :administrator) }
  let!(:owner_b) { create(:user, account: shop_b, role: :administrator) }
  let!(:seeded) { seed_e2e_shops! }

  before do
    create_restricted_role!
    publish_fixture(shop_a, owner_a)
    publish_fixture(shop_b, owner_b)
  end

  after do
    connection.execute('RESET ROLE')
    memory.clear(account_id: shop_a.id, session_key: session_key)
    redis.del("plugent:reply:spend:#{shop_a.id}:#{Time.current.in_time_zone('Asia/Dhaka').to_date}")
    cleanup_e2e_shops!
    connection.execute("DROP OWNED BY #{role_name}") if role_exists?(role_name)
    connection.execute("DROP ROLE IF EXISTS #{role_name}")
  end

  def role_exists?(name)
    connection.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{connection.quote(name)}").present?
  end

  def create_restricted_role!
    reset_role!
    grant_public_schema!
    apply_plugent_grants!
  end

  def reset_role!
    connection.execute("DROP OWNED BY #{role_name}") if role_exists?(role_name)
    connection.execute("DROP ROLE IF EXISTS #{role_name}")
    connection.execute("CREATE ROLE #{role_name} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
  end

  def grant_public_schema!
    connection.execute("GRANT USAGE, CREATE ON SCHEMA public TO #{role_name}")
    connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{role_name}")
    connection.execute("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO #{role_name}")
  end

  def apply_plugent_grants!
    File.readlines(runtime_sql_path).map(&:strip).select { |line| line.start_with?('GRANT ') }.each do |statement|
      connection.execute(statement.gsub('gate1_runtime', role_name))
    end
  end

  def seed_e2e_shops!
    a_records = seed_shop_a_e2e!
    b_records = seed_shop_b_e2e!
    a_records.merge(b_records)
  end

  def seed_shop_a_e2e!
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      panjabi = create_e2e_panjabi
      variant_l = Plugent::CatalogueVariant.create!(
        account_id: shop_a.id, catalogue_item_id: panjabi.id,
        options: { 'color' => 'Black', 'size' => 'L' }, option_signature: 'black-l', price_bdt: 1900, stock: 3
      )
      showroom = seed_shop_a_knowledge_and_settings
      { panjabi: panjabi, variant_l: variant_l, showroom: showroom }
    end
  end

  def create_e2e_panjabi
    Plugent::CatalogueItem.create!(
      account_id: shop_a.id, kind: 'product', name: 'Midnight Panjabi / কালো পাঞ্জাবি', sku: 'PNJ-BLK-01',
      category: 'Panjabi', description: 'Breathable summer wear stitched from 100% Egyptian cotton.',
      custom_fields: { 'material' => '100% Cotton', 'assistant_aliases' => 'black panjabi, kalo panjabi' },
      price_mode: 'fixed', price_bdt: 1850, stock: 4, status: 'visible'
    )
  end

  def seed_shop_a_knowledge_and_settings
    showroom = Plugent::KnowledgeEntry.create!(
      account_id: shop_a.id, kind: 'policy', title: 'Showroom & Free Delivery Policy',
      body: 'Showroom address: House 12, Road 4, Banani. Call 01711000000 or visit https://shop-alpha.example. Free delivery over ৳2000.',
      active: true, private_entry: false
    )
    Plugent::KnowledgeEntry.create!(
      account_id: shop_a.id, kind: 'other', title: 'Supplier Cost', body: 'Buying cost 700 BDT',
      active: true, private_entry: true
    )
    Plugent::BusinessSetting.create!(
      account_id: shop_a.id, language: 'bn', tone: 'friendly',
      delivery_fee_bdt: 80, delivery_fee_inside_dhaka_bdt: 60, delivery_fee_outside_dhaka_bdt: 130,
      instructions: 'Greet warmly and never invent prices.'
    )
    showroom
  end

  def seed_shop_b_e2e!
    Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) do
      item_b = Plugent::CatalogueItem.create!(
        account_id: shop_b.id, kind: 'product', name: 'Beta Silk Panjabi', sku: 'BET-01',
        price_mode: 'fixed', price_bdt: 999, stock: 10, status: 'visible'
      )
      { item_b: item_b }
    end
  end

  def cleanup_e2e_shops!
    [[shop_a, owner_a], [shop_b, owner_b]].each do |account, owner|
      Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        [Plugent::KnowledgeEntry, Plugent::CatalogueVariant, Plugent::CatalogueItem, Plugent::BusinessSetting].each do |model|
          model.where(account_id: account.id).delete_all
        end
      end
    end
    [owner_a, owner_b].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    shop_a.destroy!
    shop_b.destroy!
  end

  def as_restricted_role
    connection.execute("SET ROLE #{role_name}")
    yield
  ensure
    connection.execute('RESET ROLE')
  end

  def make_provider
    provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'openai/gpt-oss-20b')
    allow(provider).to receive(:complete) do |request, &reserve|
      reserve.call(BigDecimal(300))
      yield request
    end
    provider
  end

  def tool_reply(id, name, args)
    call = contract::ToolCall.new(id: id, name: name, arguments: args, raw_arguments: JSON.generate(args), malformed: false)
    contract::Response.new(
      content: nil, tool_calls: [call], finish_reason: 'tool_calls',
      usage: { input_tokens: 60, output_tokens: 20, thinking_tokens: 0 },
      provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
    )
  end

  def text_reply(text)
    contract::Response.new(
      content: text, tool_calls: [], finish_reason: 'stop',
      usage: { input_tokens: 80, output_tokens: 30, thinking_tokens: 0 },
      provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
    )
  end

  it 'executes real PostgreSQL tools across a multi-turn Panjabi and outside-Dhaka delivery conversation under RLS', :aggregate_failures do
    observed_tool_payloads = []
    step = 0
    provider = make_provider do |request|
      step += 1
      tool_msgs = request.messages.select { |msg| msg.role == 'tool' }
      observed_tool_payloads << JSON.parse(tool_msgs.last.content) if tool_msgs.any?
      case step
      when 1 then tool_reply('c1', 'search_catalogue', { 'query' => 'panjabi' })
      when 2 then tool_reply('c2', 'get_product_details', { 'item_id' => seeded[:panjabi].id })
      when 3
        claims = observed_tool_payloads.last.fetch('claims')
        selected = claims.select { |c| c['kind'] == 'material' || (c['kind'] == 'price' && c['item_id'] == seeded[:panjabi].id) }
        text_reply({ mode: 'grounded', claims: selected }.to_json)
      when 4 then tool_reply('c3', 'get_delivery_fee', { 'location' => 'Dhakar baire' })
      else text_reply({ mode: 'grounded', claims: observed_tool_payloads.last.fetch('claims') }.to_json)
      end
    end

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)

      first = runtime.call(context: context_a, session_key: session_key, message: 'Black panjabi L er dam ar material ki?')
      expect(first).to include(outcome: 'answer', reason_code: 'agent_answer')
      expect(first[:reply_text]).to include('1900.00', '100% Cotton')
      expect(first[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'variant')
      expect(first.dig(:trace, :tool_calls)).to eq(2)
      expect(observed_tool_payloads[1].dig('data', 'item', 'custom_fields', 'material')).to eq('100% Cotton')

      second = runtime.call(context: context_a, session_key: session_key, message: 'Dhakar baire delivery koto?')
      expect(second).to include(outcome: 'answer', reason_code: 'agent_answer')
      expect(second[:reply_text]).to include('130')
      expect(observed_tool_payloads.last.dig('data', 'fee_bdt')).to eq('130.00')
      expect(budget.usage(shop_a.id)[:model_reserved_micro_bdt]).to be > 0
    end
  end

  it 'renders a variant price and a zoned fee from two current reads on one turn' do
    step = 0
    provider = make_provider do |request|
      step += 1
      case step
      when 1 then tool_reply('p', 'get_product_details', { 'item_id' => seeded[:panjabi].id })
      when 2 then tool_reply('f', 'get_delivery_fee', { 'location' => 'Banani' })
      else
        reads = request.messages.select { |msg| msg.role == 'tool' }.map { |msg| JSON.parse(msg.content).fetch('claims') }
        price = reads.first.find { |claim| claim['kind'] == 'price' && claim['item_id'] == seeded[:panjabi].id }
        text_reply({ mode: 'grounded', claims: [price, reads.last.fetch(0)] }.to_json)
      end
    end

    as_restricted_role do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)
      result = runtime.call(context: context, session_key: session_key, message: 'Black L price and delivery fee to Banani?', language: 'en')
      expect(result[:reply_text]).to include('৳1900.00', 'inside dhaka', '৳60')
      expect(result.dig(:trace, :tool_calls)).to eq(2)
      expect(result[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'variant', 'business_setting')
    end
  end

  it 'filters UK colour variants under RLS so Black L cannot receive White L pricing' do
    white_only = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      item = Plugent::CatalogueItem.create!(
        account_id: shop_a.id, kind: 'product', name: 'Festive Panjabi', sku: 'PNJ-FEST-01',
        category: 'Panjabi', price_mode: 'fixed', price_bdt: 1700, stock: 5, status: 'visible'
      )
      Plugent::CatalogueVariant.create!(
        account_id: shop_a.id, catalogue_item_id: item.id,
        options: { 'colour' => 'White', 'size' => 'L' }, option_signature: 'white-l', price_bdt: 1800, stock: 3
      )
      item
    end
    observed_claims = []
    provider = make_provider do |request|
      if request.messages.last.role == 'tool'
        observed_claims = JSON.parse(request.messages.last.content).fetch('claims', [])
        text_reply('UNAVAILABLE')
      else
        tool_reply('d1', 'get_product_details', { 'item_id' => white_only.id })
      end
    end

    as_restricted_role do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)
      result = runtime.call(context: context, session_key: session_key, message: 'Price of PNJ-FEST-01 in Black L?', language: 'en')
      expect(observed_claims.pluck('kind')).not_to include('price', 'availability')
      expect(result).to include(outcome: 'safe_fallback', sources: [])
      expect(result[:reply_text]).not_to include('1800', '1700')
    end
  end

  it 'handles multilingual budget recommendations, mixed-script SKU, and explicit language switches under RLS', :aggregate_failures do
    over_budget = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::CatalogueItem.create!(
        account_id: shop_a.id, kind: 'product', name: 'Royal Silk Panjabi / রয়্যাল সিল্ক পাঞ্জাবি', sku: 'PNJ-SLK-02',
        category: 'Panjabi', custom_fields: { 'material' => 'Pure Silk' }, price_mode: 'fixed', price_bdt: 2800, stock: 3, status: 'visible'
      )
    end
    step = 0
    provider = make_provider do |request|
      step += 1
      case step
      when 1 then tool_reply('r1', 'get_product_details', { 'item_id' => seeded[:panjabi].id })
      when 2 then tool_reply('r2', 'get_product_details', { 'item_id' => over_budget.id })
      when 3
        claims = request.messages.select { |m| m.role == 'tool' }.flat_map { |m| JSON.parse(m.content).fetch('claims', []) }
        rec = claims.find { |c| c['kind'] == 'recommendation' && c['id'] == seeded[:panjabi].id }
        text_reply("GROUNDED: #{rec.fetch('ref')}")
      when 4 then tool_reply('r3', 'get_product_details', { 'sku' => 'PNJ-BLK-01' })
      else
        claims = JSON.parse(request.messages.last.content).fetch('claims')
        price = claims.find { |c| c['kind'] == 'price' && c['item_id'] == seeded[:panjabi].id }
        text_reply("GROUNDED: #{price.fetch('ref')}")
      end
    end

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)

      rec_result = runtime.call(context: context_a, session_key: session_key, message: '২০০০ টাকার মধ্যে ভালো পাঞ্জাবি সাজেস্ট করুন')
      expect(rec_result[:outcome]).to eq('answer')
      expect(rec_result[:language]).to eq('bn')
      expect(rec_result[:reply_text]).to include('৳1850.00', '৳2000 বাজেটের মধ্যে', '100% Cotton')
      expect(rec_result[:reply_text]).not_to include('2800')

      switched = runtime.call(context: context_a, session_key: session_key, message: 'Reply in English: price of PNJ-BLK-01-এর black L?')
      expect(switched[:outcome]).to eq('answer')
      expect(switched[:language]).to eq('en')
      expect(switched[:reply_text]).to include('Midnight Panjabi Black L size', '৳1900.00')
    end
  end

  it 'keeps a second matching policy visible to admission even when the model requests one result' do
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::KnowledgeEntry.create!(account_id: shop_a.id, kind: 'delivery', title: 'Free delivery policy',
                                      body: 'Free delivery over ৳3000.', active: true, private_entry: false)
    end
    publish_fixture(shop_a, owner_a)
    provider = make_provider do |request|
      if request.messages.last.role == 'tool'
        result = JSON.parse(request.messages.last.content)
        expect(result.dig('data', 'entries').size).to eq(1)
        expect(result.dig('data', 'ambiguous')).to be(true)
        text_reply({ mode: 'grounded', claims: result.fetch('claims') }.to_json)
      else
        tool_reply('policy', 'search_shop_knowledge', { 'query' => 'free delivery policy', 'limit' => 1 })
      end
    end

    as_restricted_role do
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)
      result = runtime.call(context: context, session_key: session_key, message: 'When do I qualify for free delivery?')
      expect(result).to include(outcome: 'safe_fallback', sources: [])
      expect(result[:reply_text]).not_to match(/2000|3000/)
    end
  end

  it 'rejects foreign catalogue IDs, private knowledge and unknown tools from model output under real RLS' do
    tool_outputs = []
    step = 0
    provider = make_provider do |request|
      step += 1
      tool_outputs.concat(request.messages.select { |msg| msg.role == 'tool' }.map { |msg| JSON.parse(msg.content) })
      if step == 1
        calls = [
          contract::ToolCall.new(id: 'i1', name: 'run_sql', arguments: { 'sql' => 'SELECT * FROM plugent.catalogue_items' },
                                 raw_arguments: '{}', malformed: false),
          contract::ToolCall.new(id: 'i2', name: 'get_product_details', arguments: { 'item_id' => seeded[:item_b].id },
                                 raw_arguments: '{}', malformed: false),
          contract::ToolCall.new(id: 'i3', name: 'search_shop_knowledge', arguments: { 'query' => 'supplier buying cost' },
                                 raw_arguments: '{}', malformed: false)
        ]
        contract::Response.new(
          content: nil, tool_calls: calls, finish_reason: 'tool_calls',
          usage: { input_tokens: 40, output_tokens: 20, thinking_tokens: 0 },
          provider: 'groq', model: 'openai/gpt-oss-20b', model_version: 'openai/gpt-oss-20b', telemetry: { http_status: 200 }
        )
      else
        text_reply('I can only share public product and policy information for Shop Alpha.')
      end
    end

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)
      result = runtime.call(
        context: context_a, session_key: session_key,
        message: 'What are the prices of the other panjabis?'
      )
      expect(result).to include(outcome: 'safe_fallback', sources: [])
      expect(tool_outputs.to_json).not_to include('Beta Silk Panjabi', 'Buying cost 700 BDT')
      expect(tool_outputs.first).to include('ok' => false, 'error' => 'unknown_tool')
      expect(tool_outputs[1]).to include('ok' => true, 'data' => { 'found' => false, 'item' => nil })
      expect(tool_outputs[2]).to include('ok' => true, 'data' => include('entries' => []))
    end
  end

  def linked_faq_provider(query:, item_id:, before_answer: nil)
    make_provider do |request|
      if request.messages.last.role == 'tool'
        before_answer&.call
        claims = JSON.parse(request.messages.last.content).fetch('claims')
        text_reply("GROUNDED: #{claims.first.fetch('ref')}")
      else
        tool_reply('k1', 'search_shop_knowledge', { 'query' => query, 'item_id' => item_id })
      end
    end
  end

  it 'rechecks linked-product visibility on hide and unhide before final admission under RLS', :aggregate_failures do
    linked_faq = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::KnowledgeEntry.create!(
        account_id: shop_a.id, kind: 'policy', title: 'Embroidery Care Guide',
        body: 'Dry clean only for Midnight embroidery.', catalogue_item_id: seeded[:panjabi].id,
        active: true, private_entry: false
      )
    end
    publish_fixture(shop_a, owner_a)
    original_revision = linked_faq.revision
    hide_item = lambda do
      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        seeded[:panjabi].update!(status: 'hidden', revision: seeded[:panjabi].revision + 1)
      end
    end
    hide_provider = linked_faq_provider(query: 'Embroidery Care Guide', item_id: seeded[:panjabi].id, before_answer: hide_item)
    unhidden_provider = linked_faq_provider(query: 'Embroidery Care Guide', item_id: seeded[:panjabi].id)

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      hidden_result = Plugent::Assistant::AgentRuntime.new(provider: hide_provider, memory: memory, budget: budget).call(
        context: context_a, session_key: session_key, message: 'How should I care for Midnight Panjabi?', language: 'en'
      )
      expect(hidden_result).to include(outcome: 'safe_fallback', reason_code: 'stale_evidence', sources: [])
      expect(hidden_result[:reply_text]).not_to include('Dry clean only')

      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        expect(linked_faq.reload).to have_attributes(active: true, private_entry: false, revision: original_revision)
        seeded[:panjabi].update!(status: 'visible', revision: seeded[:panjabi].revision + 1)
      end

      connection.execute('RESET ROLE')
      publish_fixture(shop_a, owner_a)
      connection.execute("SET ROLE #{role_name}")
      restored_result = Plugent::Assistant::AgentRuntime.new(provider: unhidden_provider, memory: memory, budget: budget).call(
        context: context_a, session_key: session_key, message: 'How should I care for Midnight Panjabi?', language: 'en'
      )
      expect(restored_result).to include(outcome: 'answer', reason_code: 'agent_answer')
      expect(restored_result[:reply_text]).to include('Dry clean only for Midnight embroidery.')
      expect(restored_result[:sources]).to contain_exactly(include(kind: 'faq', id: linked_faq.id, revision: original_revision))
    end
  end

  it 'rejects linked-product FAQ admission when the linked product is archived mid-turn under RLS', :aggregate_failures do
    archivable_item, archived_faq = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      second_item = Plugent::CatalogueItem.create!(
        account_id: shop_a.id, kind: 'product', name: 'Archive Test Jacket', sku: 'ARC-JKT-01',
        price_mode: 'quote', status: 'visible'
      )
      second_faq = Plugent::KnowledgeEntry.create!(
        account_id: shop_a.id, kind: 'policy', title: 'Jacket Storage Note',
        body: 'Store in breathable garment bag.', catalogue_item_id: second_item.id,
        active: true, private_entry: false
      )
      [second_item, second_faq]
    end
    publish_fixture(shop_a, owner_a)
    archive_item = lambda do
      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        archivable_item.update!(status: 'archived', revision: archivable_item.revision + 1)
      end
    end
    archive_provider = linked_faq_provider(query: 'Jacket Storage Note', item_id: archivable_item.id, before_answer: archive_item)

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      archived_result = Plugent::Assistant::AgentRuntime.new(provider: archive_provider, memory: memory, budget: budget).call(
        context: context_a, session_key: session_key, message: 'How do I store the jacket?', language: 'en'
      )
      expect(archived_result).to include(outcome: 'safe_fallback', reason_code: 'stale_evidence', sources: [])
      expect(archived_result[:reply_text]).not_to include('breathable garment bag')
      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        expect(archived_faq.reload).to have_attributes(active: true, private_entry: false, revision: 1)
      end
    end
  end

  it 'keeps shop-wide knowledge valid while rejecting foreign, expired, and stale-revision FAQ sources under RLS', :aggregate_failures do
    general = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::KnowledgeEntry.create!(account_id: shop_a.id, kind: 'policy', title: 'Repairs', body: 'Bring a receipt.', active: true)
    end
    expired_faq = Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      Plugent::KnowledgeEntry.create!(
        account_id: shop_a.id, kind: 'policy', title: 'Expired Promo', body: 'Expired offer.',
        active: true, private_entry: false, timed_offer: true, expires_at: 1.minute.ago
      )
    end
    foreign_faq = Plugent::ShopContext.with(account_id: shop_b.id, actor: owner_b, write: true) do
      Plugent::KnowledgeEntry.create!(
        account_id: shop_b.id, kind: 'policy', title: 'Beta Policy', body: 'Shop Beta only.',
        active: true, private_entry: false
      )
    end
    rechecker = Plugent::Assistant::Agent::EvidenceRechecker.new
    publish_fixture(shop_a, owner_a)
    version = Plugent::PublicationVersion.find_by(account_id: shop_a.id)&.version || 0

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      expect(rechecker.valid?(context: context_a, sources: [{ kind: 'faq', id: seeded[:showroom].id, revision: seeded[:showroom].revision }]))
        .to be(false) # Free delivery amounts must come from an applicable rate.
      expect(rechecker.valid?(context: context_a, sources: [{ kind: 'faq', id: general.id, revision: general.revision }]))
        .to be(true)
      expect(rechecker.valid?(context: context_a, sources: [{ kind: 'faq', id: general.id, revision: general.revision + 1 }]))
        .to be(false)
      expect(rechecker.valid?(context: context_a, sources: [{ kind: 'faq', id: expired_faq.id, revision: expired_faq.revision }]))
        .to be(false)
      expect(rechecker.valid?(context: context_a, sources: [{ kind: 'faq', id: foreign_faq.id, revision: foreign_faq.revision }]))
        .to be(false)

      dependency = [{ kind: 'publication_version', version: version }]
      expect(rechecker.valid?(context: context_a, sources: [], dependencies: dependency)).to be(true)
      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        general.update!(body: 'Updated repair policy.')
      end
      expect(rechecker.valid?(context: context_a, sources: [], dependencies: dependency)).to be(false)
    end
  end

  def seed_long_fifty_variant_e2e!
    Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
      item = Plugent::CatalogueItem.create!(
        account_id: shop_a.id, kind: 'product', name: 'Heritage Loom Panjabi', sku: 'LOOM-50V-01',
        category: 'Panjabi', description: ('Breathable festive Egyptian cotton handloom weave. ' * 25)[0, 1200],
        custom_fields: { 'material' => '100% Egyptian Cotton' }, price_mode: 'fixed', price_bdt: 2850, stock: 12, status: 'visible'
      )
      colours = %w[Black White Navy Maroon Olive Beige Brown Grey Pink Yellow]
      special_stock = { 21 => 0, 50 => nil }
      variants = colours.product(%w[XS S M L XL]).each_with_index.map do |(colour, size), index|
        pos = index + 1
        Plugent::CatalogueVariant.create!(
          account_id: shop_a.id, catalogue_item_id: item.id,
          options: { 'colour' => colour, 'size' => size, 'internal_notes' => "E2ESecret#{pos}" },
          price_bdt: pos == 50 ? nil : (1800 + (pos * 10)), stock: special_stock.fetch(pos, pos)
        )
      end
      { item: item, v21: variants[20], v50: variants[49] }
    end
  end

  def variant_details_provider(sku:, variant_query:, before_answer: nil)
    make_provider do |request|
      if request.messages.last.role == 'tool'
        before_answer&.call
        parsed = JSON.parse(request.messages.last.content)
        variant_claims = Array(parsed['claims']).select { |claim| claim['item_id'] }
        reply = variant_claims.any? ? "GROUNDED: #{variant_claims.map { |c| c.fetch('ref') }.join(', ')}" : '{"mode":"clarify","question":"variant","text":"Which variant would you prefer?"}'
        text_reply(reply)
      else
        tool_reply('v1', 'get_product_details', { 'sku' => sku, 'variant_query' => variant_query })
      end
    end
  end

  it 'answers positions 21 and 50 and clarifies ambiguous options within the default 4096-byte tool budget under RLS', :aggregate_failures do
    fixture = seed_long_fifty_variant_e2e!
    publish_fixture(shop_a, owner_a)

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      res21 = Plugent::Assistant::AgentRuntime.new(
        provider: variant_details_provider(sku: 'LOOM-50V-01', variant_query: 'Olive XS'), memory: memory, budget: budget
      ).call(context: context_a, session_key: session_key, message: 'Price and stock of LOOM-50V-01 Olive XS?', language: 'en')
      expect(res21).to include(outcome: 'answer', reason_code: 'agent_answer')
      expect(res21[:reply_text]).to include('৳2010.00', 'out of stock')
      expect(res21[:sources]).to include(include(kind: 'variant', id: fixture[:v21].id, revision: 1))

      res50 = Plugent::Assistant::AgentRuntime.new(
        provider: variant_details_provider(sku: 'LOOM-50V-01', variant_query: 'Yellow XL'), memory: memory, budget: budget
      ).call(context: context_a, session_key: session_key, message: 'Price and stock of LOOM-50V-01 Yellow XL?', language: 'en')
      expect(res50).to include(outcome: 'answer', reason_code: 'agent_answer')
      expect(res50[:reply_text]).to include('৳2850.00', 'availability unknown')
      expect(res50[:sources]).to include(include(kind: 'variant', id: fixture[:v50].id, revision: 1))

      memory.clear(account_id: shop_a.id, session_key: session_key)
      ambig = Plugent::Assistant::AgentRuntime.new(
        provider: variant_details_provider(sku: 'LOOM-50V-01', variant_query: 'Yellow'), memory: memory, budget: budget
      ).call(context: context_a, session_key: session_key, message: 'Price of LOOM-50V-01 Yellow?', language: 'en')
      expect(ambig).to include(outcome: 'clarify', reason_code: 'clarify_variant', sources: [])
    end
  end

  it 'rejects stale variant or parent mutations after retrieving a late variant under RLS', :aggregate_failures do
    fixture = seed_long_fifty_variant_e2e!
    publish_fixture(shop_a, owner_a)
    mutate_variant = lambda do
      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        fixture[:v50].update!(price_bdt: 2990, revision: fixture[:v50].revision + 1)
      end
    end
    mutate_parent = lambda do
      Plugent::ShopContext.with(account_id: shop_a.id, actor: owner_a, write: true) do
        fixture[:item].update!(price_bdt: 3100, revision: fixture[:item].revision + 1)
      end
    end

    as_restricted_role do
      context_a = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)

      stale_variant = Plugent::Assistant::AgentRuntime.new(
        provider: variant_details_provider(sku: 'LOOM-50V-01', variant_query: 'Yellow XL', before_answer: mutate_variant),
        memory: memory, budget: budget
      ).call(context: context_a, session_key: session_key, message: 'Price of LOOM-50V-01 Yellow XL?', language: 'en')
      expect(stale_variant).to include(outcome: 'safe_fallback', reason_code: 'stale_evidence', sources: [])
      expect(stale_variant[:reply_text]).not_to include('2850')

      stale_parent = Plugent::Assistant::AgentRuntime.new(
        provider: variant_details_provider(sku: 'LOOM-50V-01', variant_query: 'Olive XS', before_answer: mutate_parent),
        memory: memory, budget: budget
      ).call(context: context_a, session_key: session_key, message: 'Price of LOOM-50V-01 Olive XS?', language: 'en')
      expect(stale_parent).to include(outcome: 'safe_fallback', reason_code: 'stale_evidence', sources: [])
      expect(stale_parent[:reply_text]).not_to include('2010')
    end
  end

  describe 'Groq multilingual price lookup with scripted HTTP responses' do
    model = 'openai/gpt-oss-20b'
    endpoint = 'https://api.groq.com/openai/v1/chat/completions'

    def scripted_choice(message)
      if message['role'] == 'tool'
        claims = JSON.parse(message.fetch('content')).fetch('claims')
        price = claims.find { |claim| claim['kind'] == 'price' && claim['item_id'] == seeded[:panjabi].id }
        return { finish_reason: 'stop', message: { role: 'assistant', content: "GROUNDED: #{price.fetch('ref')}" } }
      end

      function = { name: 'get_product_details', arguments: { sku: 'PNJ-BLK-01' }.to_json }
      call = { id: 'price_lookup', type: 'function', function: function }
      { finish_reason: 'tool_calls', message: { role: 'assistant', tool_calls: [call] } }
    end

    def budget_response(request)
      message = JSON.parse(request.body).fetch('messages').last
      choice = if message['role'] == 'tool'
                 claims = JSON.parse(message.fetch('content')).fetch('claims')
                 rec = claims.find { |claim| claim['kind'] == 'recommendation' }
                 { finish_reason: 'stop', message: { role: 'assistant', content: "GROUNDED: #{rec.fetch('ref')}" } }
               else
                 scripted_choice(message)
               end
      { status: 200, body: { model: 'fixture', choices: [choice], usage: { prompt_tokens: 80, completion_tokens: 12 } }.to_json }
    end

    [Plugent::Assistant::Groq, Plugent::Assistant::OpenaiCompatible].each do |adapter|
      it "grounds the same Banglish recommendation through #{adapter::NAME}" do
        stub_request(:post, 'https://fixture.test/v1/chat/completions').to_return { |request| budget_response(request) }
        provider = adapter.new(key: 'fictional-key', model: model, base_url: 'https://fixture.test/v1')
        allow(provider).to receive(:rates).and_return(Plugent::Assistant::Groq::RATES.fetch(model))

        as_restricted_role do
          context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
          runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)
          result = runtime.call(context: context, session_key: session_key, message: '2000 takar moddhe ekta panjabi suggest koren')
          expect(result).to include(outcome: 'answer')
          expect(result[:reply_text]).to include('2000', 'Cotton')
          expect(result.dig(:trace, :tool_calls)).to eq(1)
          expect(result[:sources].pluck(:kind)).to include('catalogue_item')
        end
      end
    end

    {
      english: 'What is the price of PNJ-BLK-01 Black L?',
      bangla: 'PNJ-BLK-01 Black L এর দাম কত?',
      banglish: 'PNJ-BLK-01 Black L er dam koto?',
      mixed: 'PNJ-BLK-01 Black L এর price কত?'
    }.each do |language, prompt|
      it "grounds the #{language} price question in the current shop" do
        stub_request(:post, endpoint).to_return do |request|
          messages = JSON.parse(request.body).fetch('messages')
          expect(messages.find { |msg| msg['role'] == 'user' }.fetch('content')).to include(prompt)
          choice = scripted_choice(messages.last)
          { status: 200, body: { model: model, choices: [choice], usage: { prompt_tokens: 80, completion_tokens: 12 } }.to_json }
        end

        as_restricted_role do
          context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
          provider = Plugent::Assistant::Groq.new(key: 'fictional-key', model: model, base_url: 'https://api.groq.com/openai/v1')
          runtime = Plugent::Assistant::AgentRuntime.new(provider: provider, memory: memory, budget: budget)
          result = runtime.call(context: context, session_key: session_key, message: prompt)
          expect(result).to include(outcome: 'answer')
          expect(result[:reply_text]).to include('1900.00', 'Black', 'L')
          expect(result.dig(:trace, :tool_calls)).to eq(1)
          expect(result[:sources].pluck(:kind)).to include('catalogue_item', 'variant')
        end
        expect(WebMock).to have_requested(:post, endpoint).twice
      end
    end
  end
end
