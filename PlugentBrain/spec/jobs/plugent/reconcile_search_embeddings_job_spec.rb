# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::ReconcileSearchEmbeddingsJob do
  it 'queues every active shop that started Plugent and nothing while the encoder is off' do
    started = create(:account, plugent_catalogue_started: true)
    create(:account, plugent_catalogue_started: false)
    create(:account, plugent_catalogue_started: true, status: :suspended)

    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) do
      expect { described_class.perform_now }.not_to have_enqueued_job(Plugent::IndexSearchEmbeddingsJob)
    end
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') do
      expect { described_class.perform_now }.to have_enqueued_job(Plugent::IndexSearchEmbeddingsJob).with(started.id).exactly(:once)
    end
  end
end
