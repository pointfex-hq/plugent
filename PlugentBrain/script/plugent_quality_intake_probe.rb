# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
abort 'Provider must be disabled' if Plugent::Assistant::Gemini.new.configured?

owner = User.find(1)
http = ActionDispatch::Integration::Session.new(Rails.application)
headers = owner.create_new_auth_token
check = lambda { |label, value|
  raise label unless value

  puts "PASS #{label}"
}
question = "Optical alignment #{SecureRandom.hex(4)}"
params = { title: 'Bench procedure', body: "We document #{question} after inspection.", kind: 'faq', active: true }
http.post('/api/v1/accounts/1/plugent/knowledge', headers: headers, as: :json, params: params)
entry = JSON.parse(http.response.body).fetch('data')
check.call('Owner manually publishes with the provider off', http.response.status == 201 && entry.fetch('active'))
Plugent::ShopContext.with(account_id: 1, actor: owner, owner: true, write: true) do
  Plugent::KnowledgeEntry.create!(account_id: 1, title: 'Expired bench procedure', body: question, kind: 'faq', expires_at: 1.day.ago)
  Plugent::KnowledgeEntry.create!(account_id: 1, title: 'Private bench procedure', body: question, kind: 'faq', private_entry: true)
  Plugent::KnowledgeEntry.create!(account_id: 1, title: 'Scoped bench procedure', body: question, kind: 'faq', category: 'unrelated')
end

store = Plugent::Assistant::PreviewTurns.new(account_id: 1, actor_id: owner.id)
request = SecureRandom.uuid
turn = store.create(request_id: request, preview_session_id: nil, text: "#{question}?") do |request_id, server_id|
  Plugent::PreviewTurnJob.perform_now(1, owner.id, request_id, server_id)
end
reply = store.show(turn.fetch(:turn_id))
check.call('Body-only match appears in the preview without excluded rows', reply[:outcome] == 'answer' &&
           reply[:reply_text].include?(question) && reply[:sources].size == 1)
source = reply[:sources].sole
check.call('Preview includes knowledge source and revision', source[:kind] == 'faq' && source[:revision] == entry.fetch('revision') &&
           Base64.urlsafe_decode64(source[:id]) == "faq:#{entry.fetch('id')}")
reply = Plugent::Assistant::GroundedReply.new(account_id: 1, actor: owner)
                                         .call(message: 'What is the price of P2-DHK-TAN?', customer_key: SecureRandom.uuid)
check.call('P2-DHK-TAN still resolves exactly', reply[:outcome] == 'answer' && reply[:reply_text].include?('৳635') &&
           reply[:metrics][:call_count].zero?)
