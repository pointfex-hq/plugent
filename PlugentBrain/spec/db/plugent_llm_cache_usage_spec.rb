# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261221100000_add_plugent_llm_cache_usage')

RSpec.describe 'Plugent LLM cache usage columns', type: :model do
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { "plugent_cache_usage_role_#{Process.pid}" }
  let!(:shop) { create(:account, name: 'Cache Usage Shop') }
  let!(:owner) { create(:user, account: shop, role: :administrator) }

  before do
    create_restricted_role!
    connection.execute(<<~SQL.squish)
      INSERT INTO plugent.llm_platform_budgets (period_kind, period_key, cache_reported_input_tokens, cached_input_tokens,
        created_at, updated_at) VALUES ('daily', '2026-12-21', 10000, 6000, now(), now())
    SQL
  end

  after do
    connection.execute('RESET ROLE')
    connection.execute("DELETE FROM plugent.llm_platform_budgets WHERE period_key = '2026-12-21'")
    connection.execute("DELETE FROM plugent.llm_attempt_ledgers WHERE account_id = #{shop.id}")
    drop_role!
    owner.account_users.delete_all
    owner.destroy!
    shop.destroy!
  end

  def create_restricted_role!
    drop_role!
    connection.execute("CREATE ROLE #{role_name} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOBYPASSRLS")
    connection.execute("GRANT USAGE ON SCHEMA public TO #{role_name}")
    connection.execute("GRANT SELECT ON ALL TABLES IN SCHEMA public TO #{role_name}")
    File.readlines(Rails.root.join('../ops/local/phase1-runtime.sql')).map(&:strip).select { |line| line.start_with?('GRANT ') }.each do |statement|
      connection.execute(statement.gsub('gate1_runtime', role_name))
    end
  end

  def drop_role!
    return unless connection.select_value("SELECT 1 FROM pg_roles WHERE rolname = #{connection.quote(role_name)}")

    connection.execute("DROP OWNED BY #{role_name}")
    connection.execute("DROP ROLE #{role_name}")
  end

  # Runs the block as the restricted runtime role with the given session settings, then rolls back.
  def as_runtime(role:, account: nil, actor: nil)
    connection.transaction do
      connection.execute("SET LOCAL ROLE #{role_name}")
      { 'plugent.runtime_role' => role, 'plugent.account_id' => account&.id, 'plugent.actor_id' => actor&.id }.each do |name, value|
        connection.select_value("SELECT set_config(#{connection.quote(name)}, #{connection.quote(value.to_s)}, true)")
      end
      yield
      raise ActiveRecord::Rollback
    end
  end

  def platform_totals
    connection.select_rows('SELECT cache_reported_input_tokens, cached_input_tokens FROM plugent.llm_platform_budgets ' \
                           "WHERE period_key = '2026-12-21'")
  end

  def attempt_sql(input_tokens:, cached_tokens:, cached_rate:)
    <<~SQL.squish
      INSERT INTO plugent.llm_attempt_ledgers (account_id, turn_id, attempt_no, profile_key, profile_fingerprint, provider, model,
        period_date, period_month, usd_to_bdt_rate, input_rate_usd_per_m, output_rate_usd_per_m, input_tokens,
        cached_input_tokens, cached_input_rate_usd_per_m, created_at, updated_at)
      VALUES (#{shop.id}, 'turn-#{SecureRandom.hex(4)}', 1, 'test', '#{'f' * 64}', 'openai_compatible', 'laguna-xs-2-1',
        '2026-12-21', '2026-12', 125, 0.4, 1.6, #{input_tokens.inspect.sub('nil', 'NULL')},
        #{cached_tokens.inspect.sub('nil', 'NULL')}, #{cached_rate.inspect.sub('nil', 'NULL')}, now(), now())
    SQL
  end

  it 'lets Platform Admin read the platform totals but never write them or read a shop ledger' do
    connection.execute(attempt_sql(input_tokens: 3000, cached_tokens: 2816, cached_rate: 0.1))
    as_runtime(role: 'assistant', account: shop) { expect(connection.select_value('SELECT count(*) FROM plugent.llm_attempt_ledgers')).to eq(1) }
    as_runtime(role: 'super_admin') do
      expect(platform_totals).to eq([[10_000, 6000]])
      expect(connection.exec_update('UPDATE plugent.llm_platform_budgets SET cached_input_tokens = 0')).to eq(0)
      expect(connection.select_value('SELECT count(*) FROM plugent.llm_attempt_ledgers')).to eq(0)
    end
    as_runtime(role: 'super_admin', actor: owner) { expect(platform_totals).to be_empty }
    as_runtime(role: 'owner', account: shop, actor: owner) { expect(platform_totals).to be_empty }
    as_runtime(role: 'assistant', account: shop) { expect(platform_totals).to eq([[10_000, 6000]]) }
  end

  it 'rejects cached tokens above the input tokens and a cached rate above the input rate' do
    connection.execute(attempt_sql(input_tokens: 3000, cached_tokens: 2816, cached_rate: 0.1))
    connection.execute(attempt_sql(input_tokens: nil, cached_tokens: nil, cached_rate: nil))
    [
      attempt_sql(input_tokens: 3000, cached_tokens: 3001, cached_rate: 0.1),
      attempt_sql(input_tokens: nil, cached_tokens: 10, cached_rate: 0.1),
      attempt_sql(input_tokens: 3000, cached_tokens: 10, cached_rate: 0.5),
      "UPDATE plugent.llm_platform_budgets SET cached_input_tokens = 10001 WHERE period_key = '2026-12-21'"
    ].each do |statement|
      expect { connection.transaction(requires_new: true) { connection.execute(statement) } }
        .to raise_error(ActiveRecord::StatementInvalid, /check constraint/)
    end
  end

  it 'migrates down and back up with its policy' do
    migration = AddPlugentLlmCacheUsage.new
    migration.verbose = false

    migration.migrate(:down)
    expect(connection.column_exists?('plugent.llm_attempt_ledgers', :cached_input_tokens)).to be(false)
    expect(connection.select_value("SELECT count(*) FROM pg_policies WHERE policyname = 'llm_platform_budgets_super_admin_read'")).to eq(0)
    migration.migrate(:up)
    expect(connection.column_exists?('plugent.llm_platform_budgets', :cache_reported_input_tokens)).to be(true)
    expect(connection.select_value("SELECT count(*) FROM pg_policies WHERE policyname = 'llm_platform_budgets_super_admin_read'")).to eq(1)
  ensure
    PlugentLlmCacheUsageSchemaV1.install(connection)
  end
end
