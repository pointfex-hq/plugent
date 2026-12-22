# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Tools::MeaningSearch do
  let(:encoder) { instance_double(Plugent::Assistant::TextEncoder) }
  let(:vector) { Array.new(Plugent::Assistant::TextEncoder::DIMENSIONS, 0.0) }

  around { |example| with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://text-encoder:8091') { example.run } }

  it 'embeds the query within the time the turn has left' do
    allow(encoder).to receive(:query).and_return(vector)

    expect(described_class.query_vector('can I send it back?', time_budget: nil, encoder: encoder)).to eq(vector)
    expect(described_class.query_vector('can I send it back?', time_budget: 3.5, encoder: encoder)).to eq(vector)
    expect(encoder).to have_received(:query).with('can I send it back?', timeout: Plugent::Assistant::TextEncoder::QUERY_TIMEOUT).ordered
    expect(encoder).to have_received(:query).with('can I send it back?', timeout: 0.5).ordered
  end

  it 'falls back to keyword search when the encoder is off, down or the turn is nearly over' do
    allow(encoder).to receive(:query).and_raise(Plugent::Assistant::TextEncoder::Unavailable)

    expect(described_class.query_vector('return policy', time_budget: 30.0, encoder: encoder)).to be_nil
    expect(described_class.query_vector('return policy', time_budget: 3.1, encoder: encoder)).to be_nil
    expect(described_class.query_vector('  ', time_budget: 30.0, encoder: encoder)).to be_nil
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) do
      expect(described_class.query_vector('return policy', time_budget: 30.0, encoder: encoder)).to be_nil
    end
    expect(encoder).to have_received(:query).once
  end
end
