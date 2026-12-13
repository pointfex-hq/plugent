# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PhotoEncoder do
  let(:endpoint) { 'http://encoder:8090/embed' }
  let(:image) { 'normalized image bytes' }
  let(:version) { described_class::VERSION }
  let(:valid_vector) { [1.0] + Array.new(511, 0.0) }

  around do |example|
    with_modified_env PLUGENT_PHOTO_ENCODER_URL: endpoint do
      example.run
    end
  end

  it 'accepts a normalized vector from the pinned version' do
    stub_request(:post, endpoint).with(body: image, headers: { 'Content-Type' => 'image/webp' })
                                 .to_return(body: { version: version, embedding: valid_vector }.to_json)

    expect(described_class.new.call(image)).to eq(valid_vector)
  end

  it 'rejects a mismatched encoder version or malformed vector' do
    stub_request(:post, endpoint).to_return(
      { body: { version: 'clip-vit-b32-e8518f8b-center-v1', embedding: valid_vector }.to_json },
      { body: { version: 'clip-vit-b32-e8518f8b-center-white-v2', embedding: valid_vector }.to_json },
      { body: { version: version, embedding: [1.0] }.to_json }
    )

    3.times do
      expect { described_class.new.call(image) }.to raise_error(described_class::Unavailable)
    end
  end

  it 'maps a timeout to the local fallback error' do
    stub_request(:post, endpoint).to_timeout

    expect { described_class.new.call(image) }.to raise_error(described_class::Unavailable)
  end

  it 'accepts several normalized query views without changing the reference endpoint' do
    stub_request(:post, "#{endpoint}/query").to_return(body: { version: version, embeddings: [valid_vector, valid_vector] }.to_json)

    expect(described_class.new.query(image)).to eq([valid_vector, valid_vector])
  end

  it 'rejects an oversized set of query views' do
    stub_request(:post, "#{endpoint}/query").to_return(body: { version: version, embeddings: Array.new(11, valid_vector) }.to_json)

    expect { described_class.new.query(image) }.to raise_error(described_class::Unavailable)
  end

  it 'accepts no usable views as a no-match input rather than an encoder failure' do
    stub_request(:post, "#{endpoint}/query").to_return(body: { version: version, embeddings: [] }.to_json)

    expect(described_class.new.query(image)).to eq([])
  end

  it 'uses a separate route for colour-balanced query views' do
    stub_request(:post, "#{endpoint}/query/balanced").to_return(body: { version: version, embeddings: [valid_vector] }.to_json)

    expect(described_class.new.query(image, balanced: true)).to eq([valid_vector])
  end
end
