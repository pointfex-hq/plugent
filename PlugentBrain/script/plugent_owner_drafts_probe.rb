# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'

owner, foreign_owner, staff = User.find(1, 2, 3)
http = ActionDispatch::Integration::Session.new(Rails.application)
path = '/api/v1/accounts/1/plugent/knowledge/suggestions'
request = { body: 'Fictional scarf price 600; আরেকটা toy; keep supplier cost 300 private' }
owner_headers = owner.create_new_auth_token

[[staff, 403], [foreign_owner, 404]].each do |user, status|
  http.post(path, params: request, headers: user.create_new_auth_token, as: :json)
  raise "Unexpected status #{http.response.status}" unless http.response.status == status

  puts "PASS Suggestions authorization returns #{status}"
end

http.post(path, params: request, headers: owner_headers, as: :json)
result = JSON.parse(http.response.body)
drafts = result.fetch('data')
raise 'Expected manual fallback' unless http.response.status == 200 && result.dig('meta', 'manual_fallback') &&
                                        drafts.size == 3 && drafts.none? { |row| row.fetch('active') } &&
                                        drafts.last.fetch('private_entry')

puts 'PASS Authorized Owner receives manual fallback with the provider disabled'
