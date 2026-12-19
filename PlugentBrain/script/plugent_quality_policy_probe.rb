# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
owner, other, staff = User.find(1, 2, 3)
http = ActionDispatch::Integration::Session.new(Rails.application)
path = '/api/v1/accounts/1/plugent/settings'
headers = owner.create_new_auth_token
check = lambda { |label, value|
  raise label unless value

  puts "PASS #{label}"
}
policy = ->(account_id, actor) { Plugent::Assistant::PreviewPolicy.load(account_id: account_id, actor: actor) }
http.get(path, headers: headers, as: :json)
original = JSON.parse(http.response.body).fetch('data')
check.call('Model defaults to off in both shops', !policy.call(1, owner).model_enabled? && !policy.call(2, other).model_enabled?)
[staff, other].zip([403, 404]).each do |actor, status|
  http.patch(path, params: { revision: original.fetch('revision'), model_written_replies: true }, headers: actor.create_new_auth_token, as: :json)
  check.call("Settings write denied with #{status}", http.response.status == status)
end
http.patch(path, params: { revision: original.fetch('revision'), model_written_replies: true,
                           assistant_channel_overrides: { test_chat: { model_written_replies: false } } }, headers: headers, as: :json)
revision = JSON.parse(http.response.body).fetch('data').fetch('revision')
check.call('Explicit false channel override wins', !policy.call(1, owner).model_enabled?)
http.patch(path, params: { revision: revision, assistant_channel_overrides: {} }, headers: headers, as: :json)
revision = JSON.parse(http.response.body).fetch('data').fetch('revision')
check.call('Owner enablement is versioned and independent by shop',
           revision > original.fetch('revision') && policy.call(1, owner).model_enabled? && !policy.call(2, other).model_enabled?)

store = Plugent::Assistant::PreviewTurns.new(account_id: 1, actor_id: owner.id)
make_turn = lambda do |version|
  job_id = nil
  response = store.create(request_id: SecureRandom.uuid, preview_session_id: nil,
                          text: 'P2-DHK-TAN price?', policy_revision: version) do |_, server_id|
    job_id = server_id
  end
  [response, job_id]
end
queued, job_id = make_turn.call(revision)
http.patch(path, params: { revision: revision, assistant_enabled: false, model_written_replies: false }, headers: headers, as: :json)
revision = JSON.parse(http.response.body).fetch('data').fetch('revision')
Plugent::PreviewTurnJob.perform_now(1, owner.id, queued.fetch(:turn_id), job_id)
check.call('Queued reply is suppressed after disable', store.show(queued.fetch(:turn_id))[:reason_code] == 'assistant_disabled')
http.patch(path, params: { revision: revision, assistant_enabled: true }, headers: headers, as: :json)
revision = JSON.parse(http.response.body).fetch('data').fetch('revision')
queued, job_id = make_turn.call(revision)
token = Rails.application.message_verifier('plugent_test_chat').verify(queued.fetch(:preview_session_id))
Plugent::Assistant::ConversationState.new.apply(1, "preview:#{token.last}", 'staff_takeover')
Plugent::PreviewTurnJob.perform_now(1, owner.id, queued.fetch(:turn_id), job_id)
check.call('Queued reply is suppressed after staff takeover', store.show(queued.fetch(:turn_id))[:reason_code] == 'waiting_for_human')

queued, job_id = make_turn.call(revision)
Plugent::PreviewTurnJob.perform_now(1, owner.id, queued.fetch(:turn_id), job_id)
check.call('Queued reply completes on the local path while eligible', store.show(queued.fetch(:turn_id))[:outcome] == 'answer')
token = Rails.application.message_verifier('plugent_test_chat').verify(queued.fetch(:preview_session_id))
Plugent::Assistant::ConversationState.new.apply(1, "preview:#{token.last}", 'staff_takeover')
http.get("/api/v1/accounts/1/plugent/test_chat/turns/#{queued.fetch(:turn_id)}", headers: headers, as: :json)
shown = JSON.parse(http.response.body).fetch('data')
check.call('Takeover before a completed preview is read suppresses the reply', shown.fetch('reason_code') == 'waiting_for_human' &&
                                                                              shown.fetch('reply_text').nil?)
