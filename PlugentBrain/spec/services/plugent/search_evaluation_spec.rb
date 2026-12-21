# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/plugent_publication')

# Offline retrieval baseline for docs/SEARCH-AND-CACHING-PLAN.md (T0.2). The fictional shops, buyer
# questions and recorded baseline live in spec/fixtures/files/plugent/search_evaluation.yml.
# A search change may add hits. It must keep every baseline hit and add no wrong hit.
# Set PLUGENT_SEARCH_EVAL_REPORT=1 to print recall by tool, language and question type.
# With PLUGENT_TEXT_ENCODER_URL set to a local encoder, shop A is indexed and meaning_baseline applies instead.
RSpec.describe 'Plugent search evaluation', type: :model do
  include PlugentPublication
  self.use_transactional_tests = false

  let(:dataset) { YAML.safe_load_file(file_fixture('plugent/search_evaluation.yml')) }
  let(:baseline) { dataset.fetch(meaning? ? 'meaning_baseline' : 'baseline') }
  let(:languages) { %w[en bn banglish] }
  let(:question_types) { %w[keyword script synonym misspelling paraphrase no_answer] }
  let(:case_fields) { %i[id tool lang category query expected] }
  let(:cases) { dataset.fetch('cases').map { |row| case_fields.zip(row).to_h } }

  def meaning?
    Plugent::Assistant::TextEncoder.configured?
  end

  it 'covers every language and question type in both tools' do
    expect(cases.pluck(:id)).to eq(cases.pluck(:id).uniq)
    cases.group_by { |row| row[:tool] }.each_value do |rows|
      expect(rows.pluck(:lang).uniq).to match_array(languages)
      expect(rows.pluck(:category).uniq).to include(*question_types)
    end
    expect(cases.pluck(:tool).uniq).to contain_exactly('catalogue', 'knowledge')
    expect(cases.count { |row| row[:category] == 'exact_sku' }).to be >= 3
    %w[baseline meaning_baseline].each do |key|
      expect(dataset.dig(key, 'hits') + dataset.dig(key, 'wrong_hits') - cases.pluck(:id)).to be_empty
    end
    expect(dataset.dig('meaning_baseline', 'model_version')).to eq(Plugent::Assistant::TextEncoder::VERSION)
  end

  context 'with two published shops sharing a SKU' do
    let(:connection) { ActiveRecord::Base.connection }
    let(:role_name) { 'plugent_search_eval_role' }
    let!(:shop_a) { create(:account, name: dataset.dig('shops', 'a', 'name')) }
    let!(:shop_b) { create(:account, name: dataset.dig('shops', 'b', 'name')) }
    let!(:owner_a) { create(:user, account: shop_a, role: :administrator) }
    let!(:owner_b) { create(:user, account: shop_b, role: :administrator) }
    let!(:fixtures) do
      { 'a' => seed_shop(shop_a, owner_a, dataset.dig('shops', 'a')), 'b' => seed_shop(shop_b, owner_b, dataset.dig('shops', 'b')) }
    end
    let(:results) { evaluate }

    before { create_restricted_role! }

    around do |example|
      WebMock.disable_net_connect!(allow_localhost: true, allow: URI(ENV.fetch('PLUGENT_TEXT_ENCODER_URL', 'http://localhost')).authority)
      example.run
    ensure
      WebMock.disable_net_connect!(allow_localhost: true)
    end

    after do
      connection.execute('RESET ROLE')
      cleanup!
    end

    def seed_shop(account, owner, shop)
      Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
        {
          'items' => create_items(account, shop.fetch('items', {})),
          'hidden_items' => create_items(account, shop.fetch('hidden_items', {})),
          'knowledge' => create_knowledge(account, shop.fetch('knowledge', {})),
          'private_knowledge' => create_knowledge(account, shop.fetch('private_knowledge', {}))
        }
      end
    end

    def create_items(account, definitions)
      definitions.transform_values do |spec|
        attributes = { kind: 'product', price_mode: 'fixed', status: 'visible' }.merge(spec.except('variants').symbolize_keys)
        item = Plugent::CatalogueItem.create!(attributes.merge(account_id: account.id))
        spec.fetch('variants', []).each do |options|
          Plugent::CatalogueVariant.create!(account_id: account.id, catalogue_item_id: item.id, options: options, stock: 2)
        end
        item.id
      end
    end

    def create_knowledge(account, definitions)
      definitions.transform_values do |spec|
        attributes = { aliases: [], active: true, private_entry: false }.merge(spec.symbolize_keys)
        Plugent::KnowledgeEntry.create!(attributes.merge(account_id: account.id)).id
      end
    end

    def create_restricted_role!
      drop_role!
      connection.execute("CREATE ROLE #{role_name} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
      connection.execute("GRANT USAGE ON SCHEMA public TO #{role_name}")
      connection.execute("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO #{role_name}")
      connection.execute("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO #{role_name}")
      runtime_sql = Rails.root.join('../ops/local/phase1-runtime.sql')
      File.readlines(runtime_sql).map(&:strip).select { |line| line.start_with?('GRANT ') }.each do |statement|
        connection.execute(statement.gsub('gate1_runtime', role_name))
      end
    end

    def drop_role!
      return unless connection.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{connection.quote(role_name)}")

      connection.execute("DROP OWNED BY #{role_name}")
      connection.execute("DROP ROLE #{role_name}")
    end

    def cleanup!
      [[shop_a, owner_a], [shop_b, owner_b]].each do |account, owner|
        Plugent::ShopContext.with(account_id: account.id, actor: owner, write: true) do
          [Plugent::KnowledgeEntry, Plugent::CatalogueVariant, Plugent::CatalogueItem].each do |model|
            model.where(account_id: account.id).delete_all
          end
        end
      end
      [owner_a, owner_b].each do |user|
        user.account_users.delete_all
        user.destroy!
      end
      [shop_a, shop_b].each(&:destroy!)
      drop_role!
    end

    def evaluate
      publish_fixture(shop_a, owner_a)
      publish_fixture(shop_b, owner_b)
      connection.execute("SET ROLE #{role_name}")
      index_meaning!
      context = Plugent::AssistantContext.for_owner_preview(account_id: shop_a.id, actor: owner_a)
      cases.to_h { |row| [row[:id], search_ids(row, context)] }
    ensure
      connection.execute('RESET ROLE')
    end

    # Runs as the restricted role, through the indexer policy, only when a local encoder is configured.
    def index_meaning!
      expect(Plugent::SearchIndex.new(shop_a.id).run.pending).to eq(0) if meaning?
    end

    def search_ids(row, context)
      arguments = { 'query' => row[:query], 'limit' => dataset.fetch('k') }
      catalogue = row[:tool] == 'catalogue'
      tool = catalogue ? Plugent::Assistant::Tools::SearchCatalogue : Plugent::Assistant::Tools::SearchShopKnowledge
      tool.new.call(arguments: arguments, context: context).fetch(:data).fetch(catalogue ? :items : :entries).pluck(:id)
    end

    def expected_ids(row)
      pool = fixtures.dig('a', row[:tool] == 'catalogue' ? 'items' : 'knowledge')
      row[:expected].map { |key| pool.fetch(key) }
    end

    def hit?(row)
      (expected_ids(row) - results.fetch(row[:id])).empty?
    end

    def wrong_hit?(row)
      row[:expected].empty? && results.fetch(row[:id]).any?
    end

    def recall(rows)
      return if rows.empty?

      total = rows.sum { |row| (expected_ids(row) & results.fetch(row[:id])).size.fdiv(row[:expected].size) }
      (total / rows.size).round(3)
    end

    def summary(rows)
      answerable, unanswerable = rows.partition { |row| row[:expected].any? }
      {
        cases: rows.size, recall: recall(answerable), hits: answerable.count { |row| hit?(row) },
        top1: answerable.count { |row| expected_ids(row).include?(results.fetch(row[:id]).first) },
        no_answer: unanswerable.size, wrong_hits: unanswerable.count { |row| wrong_hit?(row) }
      }
    end

    def report
      lines = ["Search evaluation (k=#{dataset.fetch('k')}, #{meaning? ? 'with meaning match' : 'keyword and spelling only'})"]
      cases.group_by { |row| row[:tool] }.each { |tool, rows| lines.concat(tool_report(tool, rows)) }
      lines.concat(outcome_report).join("\n")
    end

    def tool_report(tool, rows)
      by_lang = rows.group_by { |row| row[:lang] }.map { |lang, group| "  #{lang}: #{summary(group)}" }
      by_type = rows.group_by { |row| row[:category] }.map { |category, group| "  #{category}: #{summary(group)}" }
      ["#{tool}: #{summary(rows)}", *by_lang, *by_type]
    end

    def outcome_report
      hits, misses = cases.select { |row| row[:expected].any? }.partition { |row| hit?(row) }
      [
        "misses: #{misses.map { |row| "#{row[:id]} #{row[:query].inspect}" }.join(', ')}",
        "hits: #{hits.pluck(:id).sort.join(', ')}",
        "wrong hits: #{cases.select { |row| wrong_hit?(row) }.pluck(:id).sort.join(', ')}"
      ]
    end

    it 'keeps every result inside the asking shop and away from hidden or private records' do
      allowed = { 'catalogue' => fixtures.dig('a', 'items').values, 'knowledge' => fixtures.dig('a', 'knowledge').values }
      leaks = cases.reject { |row| (results.fetch(row[:id]) - allowed.fetch(row[:tool])).empty? }

      expect(leaks.pluck(:id)).to be_empty
      expect(results.fetch('c02').first).to eq(fixtures.dig('a', 'items', 'panjabi_cotton'))
      expect(results.fetch('n02')).not_to include(fixtures.dig('a', 'hidden_items', 'hidden_sherwani'))
      expect(results.fetch('kn4')).not_to include(fixtures.dig('a', 'private_knowledge', 'private_margin'))
    end

    it 'keeps every baseline hit, adds no wrong hit and holds the recall floor' do
      RSpec.configuration.reporter.message("\n#{report}") if ENV.fetch('PLUGENT_SEARCH_EVAL_REPORT', nil).present?
      lost = cases.select { |row| baseline['hits'].include?(row[:id]) && !hit?(row) }
      added = cases.select { |row| wrong_hit?(row) && baseline['wrong_hits'].exclude?(row[:id]) }

      expect(lost.pluck(:id)).to be_empty, "Lost baseline hits\n#{report}"
      expect(added.pluck(:id)).to be_empty, "New wrong hits\n#{report}"
      baseline['recall'].each do |tool, floor|
        answerable = cases.select { |row| row[:tool] == tool && row[:expected].any? }
        expect(recall(answerable)).to be >= floor, "#{tool} recall fell below #{floor}\n#{report}"
      end
    end
  end
end
