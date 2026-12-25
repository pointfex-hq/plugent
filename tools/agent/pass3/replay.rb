# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

RSpec.describe Plugent::Assistant::Tools::BusinessTools, type: :model do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { 'plugent_p21_tools_rls_test_role' }
  let(:runtime_sql_path) { Rails.root.join('../ops/local/phase1-runtime.sql') }
  let(:registry) { described_class.default_registry }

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
  it 'runs isolated stress cases' do
    require 'csv'
    raise unless ENV['PLUGENT_DISPOSABLE_STACK'] == '1' && Rails.env.test? && connection.current_database == 'pass3_test'

    edge = JSON.parse(File.read('/tools/agent/pass3/edge.json'))
    identities = {}
    rows = JSON.parse(File.read('/six/fixtures.json'))
    extra = (1..215).map { |n| ["Prism #{n}", (400 - n).to_s, n == 215 ? 'opaque' : 'clear'] }
    rows << ['Studio', 'Which clear prism costs the least?', 'Optics', ['Transmission'], extra]
    rows.concat(edge.map { |x| [x['shop'], x['question'], 'Goods', [], [[x['name'], x['price']]]] })
    prepared = rows.each_with_index.map do |row, index|
      id = index + 1
      shop, msg, category, labels, products = row
      acc = create(:account, name: shop)
      own = create(:user, account: acc, role: :administrator)
      items = []
      Plugent::ShopContext.with(account_id: acc.id, actor: own, write: true) do
        Plugent::BusinessSetting.create!(account_id: acc.id, language: 'bn', tone: 'friendly')
        fields = labels.map do |label|
          field = Plugent::ShopFieldRegistry.define!(acc, label: label, meaning: label, type: 'text')
          field.update!(publication: 'published')
          field.storage_key
        end
        fixture = edge[id - 8] if id > 7
        records = fixture ? [{ 'Name' => fixture['name'], 'Price' => fixture['price'] }] : CSV.read("/six/shop#{id}.csv", headers: true)
        records.each_with_index do |record, k|
          values = fields.zip(labels.map { |label| record[label] }).to_h.merge('supplier_cost' => "PrivateProbe#{id}")
          item = Plugent::CatalogueItem.create!(account_id: acc.id, name: record['Name'], description: fixture&.fetch('description').to_s, price_mode: 'fixed',
                                              price_bdt: record['Price'], sku: "AX-#{k + 1}", kind: [4, 6].include?(id) ? 'service' : 'product', stock: 200, status: 'visible', category: category, custom_fields: values)
          items << item
          if id == 2
            axis = Plugent::ShopFieldRegistry.define!(acc, label: 'Finish', kind: 'axis', meaning: 'Surface finish', type: 'text',
                                                         uses: %w[display filter])
            axis.update!(publication: 'published')
            %w[Matte Glossy].each { |v|
              Plugent::CatalogueVariant.create!(account_id: acc.id, catalogue_item: item, options: { axis.storage_key => v }, option_signature: v, price_bdt: 12,
                                                stock: 200)
            }
          end
        end
        if [4, 6].include?(id)
          Plugent::KnowledgeEntry.create!(account_id: acc.id, kind: 'policy', title: labels.join(' and '), body: labels.zip(products.first.drop(2)).map { |l, v|
            "#{l}: #{v}"
          }.join('. '), active: true, private_entry: false)
        end
      end
      publish_fixture(acc, own)
      [id, acc, own, items, msg, products]
    end
    create_restricted_role!
    connection.execute("SET ROLE #{role_name}")
    a = Plugent::Assistant

    memory = a::ConversationMemory.new
    cases = prepared.map do |id, acc, owner, items, msg, products|
      ctx = Plugent::AssistantContext.for_owner_preview(account_id: acc.id, actor: owner)
      items.each_with_index do |item, k|
        next if id == 7 && k < 212

        details = a::Tools::AgenticDetails.new.call(arguments: { 'sku' => item.sku }, context: ctx)
        expect(details.dig(:data, :item, :id)).to eq(item.id)
        products[k].drop(2).each { |v| expect(details.to_json).to include(v) }
        expect(details.to_json).not_to include('PrivateProbe')
        expect(details.to_json).to include('Matte', 'Glossy') if id == 2
      end
      identities[id] = items.to_h { |item| [item.id, item.name] }
      if id == 2
        variants = a::Tools::AgenticDetails.new.call(arguments: { 'sku' => items.first.sku }, context: ctx).dig(:data, :item, :variants)
        identities[id][:variants] = variants.to_h { |v| [v[:id], v[:options].values.first] }
        raise unless identities[id][:variants].values.sort == %w[Glossy Matte]
      end
      if id > 7
        details = a::Tools::AgenticDetails.new.call(arguments: { 'sku' => items.first.sku }, context: ctx)
        expect(details.dig(:data, :item, :description)).to eq(edge[id - 8]['description'])
      end
      sk = SecureRandom.hex(32)
      if [2, 4].include?(id)
        item = items.first
        state = { selected_item: { id: item.id, name: item.name, sku: item.sku } }
        user, assistant = id == 2 ? ['৫০টা matte square sticker চাই, আগের অনুমোদিত logo দিয়ে।',
                                 'Square logo sticker, ৫০টি, matte, আগের অনুমোদিত logo।'] : ['Tell me about the portable projector.',
                                                                                            'We offer the portable projector rental.']
        expect(memory.commit_proposal(account_id: acc.id, session_key: sk,
                                      proposal: { state: state, user_message: user, assistant_message: assistant })[:committed]).to eq(true)
      end
      [id, ctx, sk, msg]
    end
    prior = JSON.parse(File.read('/prior/results.json'))['turns']
    prior.concat(edge)
    questions = prior.pluck('question')
    raise unless questions == cases.map(&:last) && cases.size == 15

    profile = JSON.parse(File.read('/primary', encoding: 'bom|utf-8'))
    raise unless profile['baseUrl'] == 'https://api.groq.com/openai/v1' && ENV['PLUGENT_LIVE_PROFILE'] == '/primary'
    raise unless profile['apiKey'].start_with?('gsk_') && profile.values_at('model', 'replyMode', 'inputUsdPerMillion',
                                                                            'outputUsdPerMillion') == ['openai/gpt-oss-20b', 'agentic', 0.17, 0.36]
    raise unless a::LlmRuntimeControlService.new.resolve_active_router.nil?

    adapter = a::ProviderConfig.providers_from_env(allow_fallback: false).sole
    raise unless adapter.configured? && adapter.supports_tools? && adapter.is_a?(a::OpenaiCompatible) && adapter.model == profile['model']
    raise unless a::ProviderPricing.resolve_rates(adapter).map(&:to_f) == [0.17, 0.36] && a::ProviderPricing.usd_to_bdt_rate == 125

    limits = a::Agent::Limits.from_env
    raise unless limits.max_model_rounds == 4 && limits.max_tool_calls == 10 && a::PreviewMode.engine == 'agentic' && a::ProviderConfig.agentic_output_tokens == 1024 && !a::TextEncoder.configured?

    report = { round_limit: limits.max_model_rounds, tool_limit: limits.max_tool_calls, output_limit: a::ProviderConfig.agentic_output_tokens,
             started: Time.now.utc.iso8601, provider: 'Groq primary', model: adapter.model, mode: 'agentic', calls: 0, micro_BDT: 0, turns: [] }
    # A separately started edge phase resumes only after the original seven are closed.
    edge_only = ENV['PHASE'] == 'edge'
    if edge_only
      report = JSON.parse(File.read('/runlog/results.json'), symbolize_names: true)
      attempts = report[:turns].flat_map { |row| row[:attempts] }
      raise unless report[:turns].pluck(:question) == questions.first(7) && report[:turns].all? { |row| row[:reason] }
      raise unless report[:calls] == attempts.size && report[:micro_BDT] == attempts.sum { |j| j.fetch(:micro_BDT) }
      raise unless report[:model] == adapter.model && report[:mode] == 'agentic' && report[:stop] == 'quota'

      report[:baseline_stop] = report.delete(:stop)
      cases = cases.drop(7)
    end
    save = lambda do
      File.write('/runlog/tmp.json', JSON.pretty_generate(report))
      File.rename('/runlog/tmp.json', '/runlog/results.json')
    end
    budget = Object.new
    pending = nil
    budget.define_singleton_method(:reserve) do |_, cost|
      if report[:stop] || report[:calls] >= 60 || report[:micro_BDT] + cost > 20_000_000
        report[:stop] ||= 'cap'
        next 'budget_exceeded'
      end
      pending = cost
      nil
    end
    puts 'P3 preflight passed'
    next unless ENV['RUN_AUTHORIZED'] == 'yes'

    File.open(edge_only ? '/runlog/edge.lock' : '/runlog/run.lock', 'wx') { |f| f.puts report[:started] }
    WebMock.disable_net_connect!(allow: 'api.groq.com') if defined?(WebMock)
    original = adapter.method(:exchange)
    turn = nil
    adapter.define_singleton_method(:exchange) do |req, remaining, trace|
      q = JSON.parse(req.body)
      raise unless q['model'] == profile['model'] && q['max_tokens'] == 1024 && !req.body.include?('PrivateProbe') && req.path == '/openai/v1/chat/completions'
      raise unless pending && pending >= ((req.body.bytesize + 512) * 2125 + 1024 * 4500 + 99) / 100 && !report[:stop]

      attempt = { visible_skus: q["messages"].to_json.scan(/AX-\d+/).uniq, at: Time.now.utc.iso8601, bytes: req.body.bytesize, reservation: pending,
                micro_BDT: pending }
      pending = nil
      turn[:attempts] << attempt
      report[:calls] += 1
      report[:micro_BDT] += attempt[:reservation]
      save.call
      t = monotonic
      begin
        data = original.call(req, remaining, trace)
        i, o = data.fetch('usage', {}).values_at('prompt_tokens', 'completion_tokens')
        attempt.merge!(input: i, output: o, finish: data.dig('choices', 0, 'finish_reason'),
                       reasoning_tokens: data.dig('usage', 'completion_tokens_details', 'reasoning_tokens'))
        if i.is_a?(Integer) && o.is_a?(Integer) && i > 0 && o >= 0
          cost = (i * 2125 + o * 4500 + 99) / 100
          report[:micro_BDT] += cost - attempt[:reservation]
          attempt[:micro_BDT] = cost
          report[:stop] = 'reservation exceeded' if cost > attempt[:reservation]
        end
        data
      ensure
        attempt.merge!(ms: elapsed(t), status: trace[:http_status])
        report[:stop] = 'quota' if trace[:http_status] == 429
        report[:stop] ||= 'unknown usage' unless attempt[:input] && attempt[:output]
        save.call
      end
    end
    runtime = a::AgentRuntime.new(provider: adapter, budget: budget, memory: memory)
    cases.each do |id, ctx, sk, msg|
      break if report[:stop]

      if id > 1
        delay = [7, 8].include?(id) || report[:turns].last[:attempts].size > 1 ? 65 : 32
        remaining = Time.iso8601(report[:turns].last[:attempts].last[:at]) + delay - Time.now
        sleep remaining if remaining.positive?
      end
      old = prior[id - 1]
      turn = { id: id, shop: old['shop'], question: msg, criterion: old['criterion'], seeded: [2, 4].include?(id), previous: old['reply'],
             attempts: [] }
      report[:turns] << turn
      t = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      result = runtime.call(context: ctx, session_key: sk, message: msg, persist: false)
      tr = result.fetch(:trace)
      diagnostics = a::PreviewDiagnostics.trace(tr)[:events]
      events = diagnostics.select { |e| e[:type] == 'tool_call' }
      turn.merge!(seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - t).round(3), reason: result[:reason_code], reply: result[:reply_text],
                  diagnostics: diagnostics, tools: events, rounds: tr[:rounds], reads: tr[:tool_calls], context: tr[:used_context])
      ids = events.flat_map { |e| [e[:resolved_item_id], *Array(e[:resolved_lines]).pluck(:item_id)] }.compact
      turn[:products] = identities[id].slice(*ids, :variants)
      report[:stop] ||= 'quota' if turn[:reason] == 'provider_quota'
      report[:stop] ||= 'no dispatch' if turn[:attempts].empty?
      save.call
      puts "P3 #{id} #{turn[:reason]}"
    end

  ensure
    if Rails.env.test? && connection.current_database == 'pass3_test' && ENV['PLUGENT_DISPOSABLE_STACK'] == '1'
      connection.execute('RESET ROLE')
      connection.execute("DROP OWNED BY #{role_name}") if role_exists?(role_name)
      connection.execute("DROP ROLE IF EXISTS #{role_name}") if role_exists?(role_name)
    end
  end
end
