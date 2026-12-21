# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261221090000_add_plugent_search_embeddings')
require Rails.root.join('db/plugent/publication_version_schema_v1')

RSpec.describe 'Plugent search embeddings table', type: :model do
  self.use_transactional_tests = false

  let(:connection) { ActiveRecord::Base.connection }
  let(:role_name) { "plugent_search_embeddings_role_#{Process.pid}" }
  let!(:shop_a) { create(:account, name: 'Embedding Shop A') }
  let!(:shop_b) { create(:account, name: 'Embedding Shop B') }
  let!(:owner_a) { create(:user, account: shop_a, role: :administrator) }
  let!(:owner_b) { create(:user, account: shop_b, role: :administrator) }

  before do
    create_restricted_role!
    insert_vector(shop_a, record_id: 11)
    insert_vector(shop_b, record_id: 21)
  end

  after do
    connection.execute('RESET ROLE')
    connection.execute('DELETE FROM plugent.search_embeddings')
    drop_role!
    [owner_a, owner_b].each do |user|
      user.account_users.delete_all
      user.destroy!
    end
    [shop_a, shop_b].each(&:destroy!)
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

  def vector_literal
    "[#{([1.0] + Array.new(PlugentSearchEmbeddingsSchemaV1::DIMENSIONS - 1, 0.0)).join(',')}]"
  end

  def insert_sql(account_id, record_id, kind: 'knowledge_entry', embedding: vector_literal, digest: 'a' * 64)
    values = [account_id, connection.quote(kind), record_id, 1, connection.quote('multilingual-e5-small-test'),
              connection.quote(embedding), connection.quote(digest)].join(', ')
    'INSERT INTO plugent.search_embeddings (account_id, record_kind, record_id, record_revision, model_version, ' \
      "embedding, content_digest, created_at, updated_at) VALUES (#{values}, now(), now())"
  end

  def insert_vector(account, record_id:, **)
    connection.execute(insert_sql(account.id, record_id, **))
  end

  # Runs the block as the restricted runtime role with the given session settings, then rolls back.
  def as_runtime(account: nil, role: nil, actor: nil)
    connection.transaction do
      connection.execute("SET LOCAL ROLE #{role_name}")
      { 'plugent.runtime_role' => role, 'plugent.account_id' => account&.id, 'plugent.actor_id' => actor&.id }.each do |name, value|
        connection.select_value("SELECT set_config(#{connection.quote(name)}, #{connection.quote(value.to_s)}, true)")
      end
      yield
      raise ActiveRecord::Rollback
    end
  end

  def visible_accounts
    connection.select_values('SELECT DISTINCT account_id FROM plugent.search_embeddings ORDER BY account_id')
  end

  it 'forces row-level security with owner, assistant and indexer policies and stays outside the publication trigger' do
    table = "'plugent.search_embeddings'::regclass"
    flags = connection.select_rows("SELECT relrowsecurity, relforcerowsecurity FROM pg_class WHERE oid = #{table}")
    policies = connection.select_values(
      "SELECT policyname FROM pg_policies WHERE schemaname = 'plugent' AND tablename = 'search_embeddings' ORDER BY 1"
    )
    triggers = connection.select_values("SELECT tgname FROM pg_trigger WHERE tgrelid = 'plugent.search_embeddings'::regclass AND NOT tgisinternal")
    version = -> { connection.select_value("SELECT version FROM plugent.publication_versions WHERE account_id = #{shop_a.id}") }

    expect(flags).to eq([[true, true]])
    expect(policies).to eq(%w[assistant_read indexer_write owner_access])
    expect(triggers).to be_empty
    expect(PlugentPublicationVersionSchemaV1::SOURCES).not_to include('search_embeddings')
    expect { as_runtime(account: shop_a, role: 'indexer') { insert_vector(shop_a, record_id: 12) } }.not_to(change(&version))
  end

  it 'lets the assistant read only its own active shop and never write' do
    as_runtime(account: shop_a, role: 'assistant') do
      expect(visible_accounts).to eq([shop_a.id])
      expect { insert_vector(shop_a, record_id: 13) }.to raise_error(ActiveRecord::StatementInvalid, /row-level security/)
    end
    # The assistant policy needs an empty actor. Shop B's owner is no member of shop A, so nothing else applies.
    as_runtime(account: shop_a, role: 'assistant', actor: owner_b) { expect(visible_accounts).to be_empty }
    shop_a.update!(status: :suspended)
    as_runtime(account: shop_a, role: 'assistant') { expect(visible_accounts).to be_empty }
  end

  it 'lets the indexer write one shop without an owner and never reach another shop' do
    as_runtime(account: shop_a, role: 'indexer') do
      insert_vector(shop_a, record_id: 14)
      connection.execute("UPDATE plugent.search_embeddings SET record_revision = 2 WHERE record_id = 14 AND account_id = #{shop_a.id}")
      expect(connection.select_value('SELECT count(*) FROM plugent.search_embeddings')).to eq(2)
      expect(connection.exec_update("UPDATE plugent.search_embeddings SET record_revision = 9 WHERE account_id = #{shop_b.id}")).to eq(0)
      expect(connection.exec_delete("DELETE FROM plugent.search_embeddings WHERE account_id = #{shop_b.id}")).to eq(0)
      expect { insert_vector(shop_b, record_id: 22) }.to raise_error(ActiveRecord::StatementInvalid, /row-level security/)
    end
    as_runtime(account: shop_a, role: 'indexer', actor: owner_b) { expect(visible_accounts).to be_empty }
  end

  it 'keeps owners inside their own shop and denies everything without a shop context' do
    as_runtime(account: shop_a, actor: owner_a) { expect(visible_accounts).to eq([shop_a.id]) }
    as_runtime(account: shop_b, actor: owner_a) do
      expect(visible_accounts).to be_empty
      expect { insert_vector(shop_b, record_id: 23) }.to raise_error(ActiveRecord::StatementInvalid, /row-level security/)
    end
    as_runtime do
      expect(visible_accounts).to be_empty
      expect(connection.select_rows('SELECT rolsuper, rolbypassrls FROM pg_roles WHERE rolname = current_user')).to eq([[false, false]])
    end
  end

  it 'rejects duplicate revisions, unknown kinds, other vector sizes and malformed digests' do
    [
      insert_sql(shop_a.id, 11),
      insert_sql(shop_a.id, 15, kind: 'private_note'),
      insert_sql(shop_a.id, 16, embedding: '[1,0,0]'),
      insert_sql(shop_a.id, 17, digest: 'not-a-digest')
    ].each do |statement|
      expect { connection.execute(statement) }.to raise_error(ActiveRecord::StatementInvalid)
    end
    expect { connection.execute(insert_sql(shop_a.id, 11, kind: 'catalogue_item')) }.not_to raise_error
  end

  it 'migrates down and back up with its policies' do
    migration = AddPlugentSearchEmbeddings.new
    migration.verbose = false
    connection.execute('DELETE FROM plugent.search_embeddings')

    migration.migrate(:down)
    expect(connection.data_source_exists?('plugent.search_embeddings')).to be(false)
    migration.migrate(:up)
    expect(connection.select_value("SELECT count(*) FROM pg_policies WHERE tablename = 'search_embeddings'")).to eq(3)
  ensure
    PlugentSearchEmbeddingsSchemaV1.install(connection) unless connection.data_source_exists?('plugent.search_embeddings')
  end
end
