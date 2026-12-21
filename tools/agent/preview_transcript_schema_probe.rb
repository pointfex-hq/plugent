# frozen_string_literal: true

# Run with Rails in a disposable test stack. Never touches the configured application's tables.
require 'open3'
require Rails.root.join('db/migrate/20261221120000_add_plugent_preview_transcript')

abort 'Disposable test stack required' unless Rails.env.test? && ENV['PLUGENT_DISPOSABLE_STACK'] == '1'

class TranscriptProbeDatabase < ActiveRecord::Base
  self.abstract_class = true
end

base = ActiveRecord::Base.connection
config = ActiveRecord::Base.connection_db_config.configuration_hash
database = "plugent_transcript_probe_#{SecureRandom.hex(6)}"
restored = "#{database}_restore"
runtime = "#{database}_runtime"
created = []
checks = []

begin
  [database, restored].each do |name|
    base.execute("CREATE DATABASE #{base.quote_column_name(name)}")
    created << name
  end
  TranscriptProbeDatabase.establish_connection(config.merge(database: database))
  connection = TranscriptProbeDatabase.connection
  connection.execute("CREATE SCHEMA plugent;
    CREATE TABLE public.accounts (id bigint PRIMARY KEY, status integer, custom_attributes jsonb);
    CREATE TABLE public.users (id bigint PRIMARY KEY);
    CREATE TABLE public.account_users (account_id bigint, user_id bigint, role integer);
    INSERT INTO public.accounts VALUES (1, 0, '{}'), (2, 0, '{}');
    INSERT INTO public.users VALUES (11), (22);
    INSERT INTO public.account_users VALUES (1, 11, 1), (2, 22, 1);")
  migration = AddPlugentPreviewTranscript.new
  migration.define_singleton_method(:connection) { connection }
  migration.up
  checks << 'upgrade_installs_forced_rls'
  flags = connection.select_rows("SELECT relrowsecurity, relforcerowsecurity FROM pg_class WHERE oid='plugent.preview_transcript_turns'::regclass").sole
  raise 'RLS missing' unless flags == [true, true]

  connection.execute("INSERT INTO plugent.preview_transcript_turns
    (account_id, actor_id, turn_id, session_key, sequence, message, result, created_at, updated_at)
    VALUES (1, 11, '#{SecureRandom.uuid}', 'fictional-session', 1, 'Fictional AB-1 price?', '{}', now(), now())")
  base.execute("CREATE ROLE #{runtime} NOLOGIN NOSUPERUSER NOBYPASSRLS NOINHERIT")
  connection.execute("GRANT USAGE ON SCHEMA public, plugent TO #{runtime};
    GRANT SELECT ON public.accounts, public.account_users, plugent.preview_transcript_turns TO #{runtime};
    GRANT INSERT ON plugent.preview_transcript_turns TO #{runtime};
    GRANT USAGE ON SEQUENCE plugent.preview_transcript_turns_id_seq TO #{runtime};")
  [[1, 11, 1], [1, 22, 0], [2, 22, 0]].each do |account, actor, expected|
    connection.transaction do
      connection.execute("SET LOCAL ROLE #{runtime}")
      connection.execute("SET LOCAL plugent.account_id = '#{account}'; SET LOCAL plugent.actor_id = '#{actor}'")
      raise 'Tenant isolation failed' unless connection.select_value('SELECT count(*) FROM plugent.preview_transcript_turns').to_i == expected
    end
  end
  checks << 'restricted_owner_and_tenant_reads'
  allowed = connection.select_value("SELECT has_table_privilege('#{runtime}', 'plugent.preview_transcript_turns', 'UPDATE') OR
    has_table_privilege('#{runtime}', 'plugent.preview_transcript_turns', 'DELETE')")
  raise 'Runtime may mutate history' if allowed
  checks << 'runtime_history_immutable'

  env = { 'PGPASSWORD' => config[:password].to_s }
  common = ['--host', config.fetch(:host).to_s, '--port', config.fetch(:port, 5432).to_s,
            '--username', config.fetch(:username).to_s]
  dump, _error, status = Open3.capture3(env, 'pg_dump', *common, '--dbname', database, '--no-owner', '--no-acl', '--clean', '--if-exists')
  raise 'Disposable dump failed' unless status.success?

  # PostgreSQL 17+ clients emit this session-only setting even for a PG16 source.
  # The test image may carry a newer client than the stack's pinned PG16 server.
  if connection.select_value('SHOW server_version_num').to_i < 170_000
    dump = dump.sub("SET transaction_timeout = 0;\n", '')
  end

  _output, _error, status = Open3.capture3(env, 'psql', *common, '--dbname', restored, '-X', '--single-transaction',
                                        '--set', 'ON_ERROR_STOP=1', stdin_data: dump)
  raise "Disposable restore failed: #{_error.lines.grep(/ERROR:|invalid command|unrecognized/).first.to_s.strip}" unless status.success?

  TranscriptProbeDatabase.connection_pool.disconnect!
  TranscriptProbeDatabase.establish_connection(config.merge(database: restored))
  connection = TranscriptProbeDatabase.connection
  raise 'Restored row lost' unless connection.select_value('SELECT count(*) FROM plugent.preview_transcript_turns').to_i == 1
  raise 'Restored policy lost' unless connection.select_value("SELECT count(*) FROM pg_policies WHERE schemaname='plugent' AND tablename='preview_transcript_turns'").to_i == 1

  checks << 'dump_restore_preserves_row_and_policy'
  begin
    migration.down
    raise 'Rollback must preserve history'
  rescue ActiveRecord::IrreversibleMigration
    checks << 'destructive_rollback_rejected'
  end
  puts JSON.generate(probe: 'preview_transcript_schema_v1', checks: checks, result: 'passed',
                     limitation: 'Minimal disposable parent schema; full application fresh-load and publication grants use the regression suite')
ensure
  TranscriptProbeDatabase.connection_pool.disconnect! if TranscriptProbeDatabase.connected?
  if created.include?(database)
    # Role grants exist only in this generated disposable database.
    TranscriptProbeDatabase.establish_connection(config.merge(database: database))
    TranscriptProbeDatabase.connection.execute("DROP OWNED BY #{runtime}") if base.select_value("SELECT 1 FROM pg_roles WHERE rolname=#{base.quote(runtime)}")
    TranscriptProbeDatabase.connection_pool.disconnect!
  end
  created.reverse_each { |name| base.execute("DROP DATABASE #{base.quote_column_name(name)} WITH (FORCE)") }
  base.execute("DROP ROLE IF EXISTS #{runtime}")
end
