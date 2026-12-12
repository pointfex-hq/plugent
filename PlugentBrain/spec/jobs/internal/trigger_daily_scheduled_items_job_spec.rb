require 'rails_helper'

RSpec.describe Internal::TriggerDailyScheduledItemsJob do
  subject(:perform_job) { described_class.perform_now }

  it 'enqueues the job' do
    expect { described_class.perform_later }.to have_enqueued_job(described_class)
      .on_queue('scheduled_jobs')
  end

  it 'queues local data retention without a hosted version check' do
    allow(Rails.env).to receive(:production?).and_return(true)

    expect { perform_job }.to have_enqueued_job(Internal::ExpireDataOperationFilesJob)
    expect(Internal::CheckNewVersionsJob).not_to have_been_enqueued
  end
end
