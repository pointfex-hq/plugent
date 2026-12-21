# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::TextEncoder do
  let(:base_url) { 'http://text-encoder:8091' }
  let(:version) { described_class::VERSION }
  let(:unit_vector) { [1.0] + Array.new(described_class::DIMENSIONS - 1, 0.0) }

  around do |example|
    with_modified_env PLUGENT_TEXT_ENCODER_URL: base_url do
      example.run
    end
  end

  def respond(path, embeddings, version: described_class::VERSION)
    stub_request(:post, "#{base_url}#{path}").to_return(body: { version: version, embeddings: embeddings }.to_json)
  end

  it 'is off unless the encoder URL is set' do
    expect(described_class).to be_configured
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: nil) { expect(described_class).not_to be_configured }
  end

  it 'embeds a buyer query on the query route with squished text' do
    stub = respond('/embed/query', [unit_vector])

    expect(described_class.new.query("  winter \n coat ")).to eq(unit_vector)
    expect(stub.with(body: { texts: ['winter coat'] }.to_json, headers: { 'Content-Type' => 'application/json' })).to have_been_requested
  end

  it 'embeds passages in order on the passage route and caps each text' do
    other = [0.0, 1.0] + Array.new(described_class::DIMENSIONS - 2, 0.0)
    stub = respond('/embed/passage', [unit_vector, other])

    expect(described_class.new.passages(['Title. Body', 'x' * 5000])).to eq([unit_vector, other])
    expect(stub.with { |request| JSON.parse(request.body)['texts'].last.length == described_class::MAX_TEXT_CHARS }).to have_been_requested
  end

  it 'rejects another model version, a wrong count and malformed or unnormalized vectors' do
    [
      [[unit_vector], 'multilingual-e5-small-other-v1'],
      [[unit_vector, unit_vector], version],
      [[[1.0]], version],
      [[Array.new(described_class::DIMENSIONS, 0.5)], version],
      [[[Float::NAN] + Array.new(described_class::DIMENSIONS - 1, 0.0)], version]
    ].each do |embeddings, served_version|
      respond('/embed/query', embeddings, version: served_version)
      expect { described_class.new.query('coat') }.to raise_error(described_class::Unavailable)
    end
  end

  it 'maps timeouts, refused connections, server errors and bad URLs to Unavailable' do
    stub_request(:post, "#{base_url}/embed/query").to_timeout.then.to_raise(Errno::ECONNREFUSED).then.to_return(status: 422)

    3.times { expect { described_class.new.query('coat') }.to raise_error(described_class::Unavailable) }
    expect { described_class.new.query('coat', timeout: 0) }.to raise_error(described_class::Unavailable)
    with_modified_env(PLUGENT_TEXT_ENCODER_URL: 'http://user:secret@text-encoder:8091') do
      expect { described_class.new.query('coat') }.to raise_error(described_class::Unavailable)
    end
  end

  it 'refuses blank or oversized batches before any request' do
    expect { described_class.new.query('   ') }.to raise_error(ArgumentError)
    expect { described_class.new.passages(Array.new(described_class::MAX_TEXTS + 1, 'text')) }.to raise_error(ArgumentError)
    expect { described_class.new.passages([]) }.to raise_error(ArgumentError)
    expect(a_request(:post, /text-encoder/)).not_to have_been_made
  end

  it 'keeps one call within its time budget' do
    http = instance_double(Net::HTTP, :use_ssl= => nil, :max_retries= => nil, :open_timeout= => nil, :write_timeout= => nil, :read_timeout= => nil)
    allow(Net::HTTP).to receive(:new).and_return(http)
    allow(http).to receive(:request).and_raise(Net::ReadTimeout)

    expect { described_class.new.query('coat', timeout: 1.0) }.to raise_error(described_class::Unavailable)
    expect(http).to have_received(:open_timeout=).with(0.3)
    expect(http).to have_received(:write_timeout=).with(0.2)
    expect(http).to have_received(:read_timeout=).with(0.5)
  end
end
