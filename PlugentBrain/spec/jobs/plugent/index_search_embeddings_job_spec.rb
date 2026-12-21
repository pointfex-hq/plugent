# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::IndexSearchEmbeddingsJob do
  let(:account) { create(:account) }
  let(:key) { "plugent:search_index:#{account.id}" }

  after { Redis::Alfred.delete(key) }

  it 'queues a shop at most once per debounce window and only when the encoder is on' do
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) do
      expect { described_class.enqueue(account.id) }.not_to have_enqueued_job(described_class)
    end
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') do
      expect { 2.times { described_class.enqueue(account.id) } }.to have_enqueued_job(described_class).with(account.id).exactly(:once)
    end
  end

  it 'keeps an Owner request working when Redis is unavailable' do
    allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)

    with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') do
      expect(described_class.enqueue(account.id)).to be_nil
    end
  end

  it 'runs the shop index only when the encoder is on and stays quiet for an unavailable shop' do
    index = instance_double(Plugent::SearchIndex, run: nil)
    allow(Plugent::SearchIndex).to receive(:new).and_return(index)

    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) { described_class.perform_now(account.id) }
    expect(Plugent::SearchIndex).not_to have_received(:new)

    with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') do
      described_class.perform_now(account.id)
      allow(index).to receive(:run).and_raise(Plugent::SearchIndex::Context::AccountUnavailable)
      expect { described_class.perform_now(account.id) }.not_to raise_error
    end
    expect(Plugent::SearchIndex).to have_received(:new).with(account.id).twice
  end
end
