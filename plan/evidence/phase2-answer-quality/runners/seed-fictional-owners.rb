# frozen_string_literal: true

abort 'Use the isolated ordinary regression database' unless ENV['POSTGRES_DATABASE'] == 'plugent_p202_probe'

accounts = (1..2).map { |index| Account.create!(name: "Fictional T1 Shop #{index}") }
3.times do |index|
  user = User.create!(name: "Fictional T1 User #{index + 1}", email: "fictional-t1-#{index + 1}@example.invalid",
                      password: "FixtureA9!#{SecureRandom.hex(16)}", confirmed_at: Time.current)
  AccountUser.create!(account: accounts.fetch(index % 2), user: user, role: index < 2 ? :administrator : :agent)
end
puts 'Synthetic fixtures seeded'
