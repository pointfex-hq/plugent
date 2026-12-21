# frozen_string_literal: true

# Opt-in development probe through the real authenticated local API and Sidekiq worker.
require 'net/http'
require 'json'
require 'digest'

raise 'explicit_live_test_authorization_required' unless ENV['PLUGENT_AUTHORIZED_LIVE_TEST'] == 'true'
owner = User.find(Integer(ENV.fetch('PLUGENT_LIVE_TEST_OWNER_ID')))
account_id = Integer(ENV.fetch('PLUGENT_LIVE_TEST_ACCOUNT_ID'))
shop = Account.find(account_id)
raise 'fictional_owner_required' unless shop.name.start_with?('Fictional ') && owner.email.end_with?('@example.test') &&
                                       owner.account_users.exists?(account_id: account_id, role: :administrator)
root = URI(ENV.fetch('PLUGENT_LIVE_TEST_BASE_URL', 'http://127.0.0.1:3000'))
raise 'local_api_only' unless root.scheme == 'http' && %w[127.0.0.1 localhost rails].include?(root.host) && root.userinfo.nil?
corpus_path = ENV.fetch('PLUGENT_COMPLEX_CORPUS', '/tmp/complex_sales_cases.json')
corpus = JSON.parse(File.read(corpus_path))
rows = []
private_rows = []
headers = owner.create_new_auth_token
last_start = nil
attempts = 0
buyer_turns = 0
turn_ids = []
known_tokens = 0
base = "/api/v1/accounts/#{account_id}/plugent/test_chat/turns"
api = lambda do |method, path, params = nil|
  http = Net::HTTP.new(root.host, root.port, nil)
  http.open_timeout = 3
  http.read_timeout = 10
  request = method == :post ? Net::HTTP::Post.new(path) : Net::HTTP::Get.new(path)
  headers.each { |key, value| request[key] = value }
  request['Content-Type'] = 'application/json'
  request.body = JSON.generate(params) if params
  response = http.request(request)
  raise "local_api_status_#{response.code}" unless response.is_a?(Net::HTTPSuccess)

  JSON.parse(response.body).fetch('data')
end
save = lambda do
  store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: owner.id)
  server_ids = turn_ids.filter_map { |id| store.send(:read, id)[:server_turn_id] }
  ledger = Plugent::ShopContext.with(account_id: account_id, actor: owner) do
    Plugent::LlmAttemptLedger.where(account_id: account_id, turn_id: server_ids).order(:id).map do |attempt|
      attempt.attributes.slice('state', 'provider', 'model', 'http_status', 'failure_class', 'input_tokens',
                               'output_tokens', 'thinking_tokens', 'wire_bytes', 'reserved_micro_bdt', 'settled_micro_bdt')
    end
  end
  known_tokens = ledger.sum { |attempt| attempt.values_at('input_tokens', 'output_tokens', 'thinking_tokens').compact.sum }
  usage_known = ledger.all? { |attempt| attempt.values_at('input_tokens', 'output_tokens', 'thinking_tokens').all? { |n| n.is_a?(Integer) } }
  attempts = [attempts, ledger.length].max
  artifact = { version: 1, provider: 'live-openai-compatible', model: 'laguna-xs-2-1',
               corpus_sha256: Digest::SHA256.file(corpus_path).hexdigest,
               harness_sha256: Digest::SHA256.file(__FILE__).hexdigest,
               buyer_turns: buyer_turns, attempts: attempts, tokens: usage_known ? known_tokens : nil,
               known_tokens_subtotal: known_tokens, attempt_ledger: ledger, cases: rows }
  File.open('/tmp/plugent-complex-live-result.json', File::WRONLY | File::CREAT | File::TRUNC, 0o600) { |f| f.write(JSON.pretty_generate(artifact)) }
  File.open('/tmp/plugent-complex-live-review.json', File::WRONLY | File::CREAT | File::TRUNC, 0o600) { |f| f.write(JSON.pretty_generate(private_rows)) }
end
turn = lambda do |text, session|
  raise 'operator_call_cap' if buyer_turns >= 18 || attempts >= 54 || known_tokens >= 350_000
  wait = last_start && 13 - (Process.clock_gettime(Process::CLOCK_MONOTONIC) - last_start)
  sleep(wait) if wait&.positive?
  last_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  buyer_turns += 1
  row = api.call(:post, base, { request_id: SecureRandom.uuid, preview_session_id: session, text: text }.compact)
  turn_ids << row.fetch('turn_id')
  expires = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 155
  while %w[queued running].include?(row['status']) && Process.clock_gettime(Process::CLOCK_MONOTONIC) < expires
    sleep 1
    row = api.call(:get, "#{base}/#{row.fetch('turn_id')}")
  end
  attempts += row.dig('trace', 'attempts').to_i
  row
end

begin
  corpus.fetch('cases').each do |fixture|
    id = fixture.fetch('id')
    setup = []
    session = nil
    if id == 'AI-03'
      setup << turn.call('Show me Black Jacket and Blue Jacket with prices.', nil)
      if setup.last['outcome'] == 'answer'
        session = setup.last.fetch('preview_session_id')
        setup << turn.call('The first one, please. What are its care instructions?', session)
      end
      unless setup.size == 2 && setup.all? { |row| row['outcome'] == 'answer' }
        rows << { case_id: id, result: 'setup_failed', reason: setup.last['reason_code'], setup_attempts: setup.sum { |r| r.dig('trace', 'attempts').to_i } }
        private_rows << { case_id: id, setup: setup }
        save.call
        puts JSON.generate(rows.last)
        break if %w[provider_quota provider_auth_failed provider_rate_limited].include?(setup.last['reason_code'])

        next
      end
    end
    row = turn.call(fixture.fetch('text'), session)
    rows << { case_id: id, result: 'observed-needs-review', status: row['status'], outcome: row['outcome'], reason: row['reason_code'],
              language: row['language'], provider: row.dig('trace', 'provider'), model: row.dig('trace', 'model'),
              attempts: row.dig('trace', 'attempts').to_i, tool_calls: row.dig('trace', 'tool_calls').to_i,
              milliseconds: row.dig('trace', 'duration_ms'), source_fields: Array(row['sources']).map { |s| s.slice('kind', 'fields_used') } }
    private_rows << { case_id: id, turn_id: row['turn_id'], reply_text: row['reply_text'], setup: setup }
    save.call
    puts JSON.generate(rows.last)
    break unless row['status'] == 'completed'
    break if %w[provider_quota provider_auth_failed provider_rate_limited].include?(row['reason_code'])
  end
ensure
  save.call
end
