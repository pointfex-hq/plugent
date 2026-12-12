# frozen_string_literal: true

abort 'Use the fictional answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
abort 'Select Groq alone for this smoke' unless ENV['PLUGENT_PRIMARY_PROVIDER'] == 'groq' && ENV['PLUGENT_FALLBACK_PROVIDER'].blank?

owner = User.find(1)
attributes = nil
begin
  Plugent::ShopContext.with(account_id: 1, actor: owner, owner: true, write: true) do
    settings = Plugent::BusinessSetting.find_by!(account_id: 1)
    attributes = settings.slice(:model_written_replies, :assistant_channel_overrides)
    settings.update!(model_written_replies: true, assistant_channel_overrides: {})
  end
  text = 'P2-DHK-TAN দাম নয়শ; DEMO-818 includes a wooden hanger; Wax seal policy: a copy is accepted; ' \
         'Eid offer ends next Thursday maybe; Paikari vendor cost 275.'
  http = ActionDispatch::Integration::Session.new(Rails.application)
  http.post('/api/v1/accounts/1/plugent/knowledge/suggestions', params: { body: text }, headers: owner.create_new_auth_token, as: :json)
  payload = JSON.parse(http.response.body)
  drafts = payload.fetch('data')
  separate = drafts.size == 5 && drafts.none? { |row| row['active'] } &&
             drafts.all? { |row| text.include?(row.fetch('original')) } &&
             drafts.count { |row| row['private_entry'] } == 1 && drafts.count { |row| row['timed_offer'] } == 1
  puts JSON.generate(draft_smoke: 'groq', status: http.response.status, separate: separate, count: drafts.size,
                     manual_fallback: payload.dig('meta', 'manual_fallback'))
  abort 'Intake did not preserve separate draft rows' unless separate && http.response.status == 200
ensure
  if attributes
    Plugent::ShopContext.with(account_id: 1, actor: owner, owner: true, write: true) do
      Plugent::BusinessSetting.find_by!(account_id: 1).update!(attributes)
    end
  end
end
