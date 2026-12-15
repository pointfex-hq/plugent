# frozen_string_literal: true

# Sidekiq -r on the isolated, scripted host only. Does not select a provider.
require_relative 'stack'
Plugent::PreviewTurnJob.before_perform do |job|
  wait = (Time.now.utc - job.enqueued_at.to_time) * 1000
  puts "P27_WAIT #{JSON.generate(turn: Digest::SHA256.hexdigest(job.arguments.fetch(2)), queueMs: wait.round(2))}"
end
