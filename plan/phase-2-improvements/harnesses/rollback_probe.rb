# frozen_string_literal: true

# Only with both worker pools drained, in the disposable stack.
require_relative 'stack'
account = Account.find(Integer(ENV.fetch('FICTIONAL_SHOP')))
owner_id = account.account_users.where(role: :administrator).sole.user_id
store = A::PreviewTurns.new(account_id: account.id, actor_id: owner_id)
memory = A::ConversationMemory.new
key = "rollback-probe:#{account.id}"
if ARGV.first == 'old'
  abort if A::PreviewTurns.const_defined?(:PRIVATE_FIELDS, false)
  keys = R.scan_each(match: "plugent:test_chat:#{account.id}:#{owner_id}:*").to_a
  current = keys.map { |k| k.split(':').last }.find { |id| A::PreviewTurns::UUID.match?(id) && store.show(id)[:memory_commit_id].present? }
  raise unless current
  exposed = store.show(current).keys & %i[memory_commit_id evidence_dependencies missing_topics]
  client = ActionDispatch::Integration::Session.new(Rails.application)
  client.host! 'localhost'
  client.get("/api/v1/accounts/#{account.id}/plugent/test_chat/turns/#{current}",
             headers: User.find(owner_id).create_new_auth_token, as: :json)
  raise unless client.response.status == 200
  fields = client.response.parsed_body.fetch('data').keys & exposed.map(&:to_s)
  puts({ old_reader_extra_fields: exposed, authenticated_owner_get: fields }.to_json)
  id = SecureRandom.uuid
  store.create(request_id: id, preview_session_id: nil, text: 'Hello')
  row = store.claim(id)
  raise unless store.complete_with_memory(id, row, { outcome: 'answer', reply_text: 'Hello' }, memory: memory,
                                         memory_proposal: { user_message: 'Hello', assistant_message: 'Hello', state: {} })
  R.setex(key, 600, id)
else
  id = R.get(key)
  raise unless store.show(id)[:status] == 'completed' && !store.claim(id)
  session = store.send(:read, id).fetch(:session_key)
  snapshot = memory.read_snapshot(account_id: account.id, session_key: "preview:#{session}")
  raise unless snapshot[:history].size == 2
  puts({ candidate_read_legacy: true, claim_rejected: true, history: snapshot[:history].size }.to_json)
end
