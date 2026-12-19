# Older queues may still contain version checks.
class Internal::CheckNewVersionsJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform(refresh_billing: false)
    false
  end
end
