# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Gemini do
  let(:provider) { described_class.new(key: 'fictional', model: described_class::RATES.keys.first) }
  let(:http) { instance_double(Net::HTTP).as_null_object }

  before do
    allow(Net::HTTP).to receive(:new).and_return(http)
  end

  it 'classifies quota failures and disables HTTP retries' do
    allow(http).to receive(:request).and_yield(Net::HTTPTooManyRequests.new('1.1', '429', 'Quota'))
    expect { provider.call(facts: { text: 'Fictional turn' }, language: 'en', mode: :interpret) }
      .to raise_error(described_class::Error, 'provider_quota')
    expect(http).to have_received(:max_retries=).with(0)
  end

  it 'classifies network timeouts for local fallback' do
    allow(http).to receive(:request).and_raise(Net::ReadTimeout)
    expect { provider.call(facts: { text: 'Fictional turn' }, language: 'en', mode: :interpret) }
      .to raise_error(described_class::Error, 'provider_timeout')
  end

  it 'classifies invalid provider JSON for local fallback' do
    response = Net::HTTPOK.new('1.1', '200', 'OK')
    allow(response).to receive(:body).and_return('{')
    allow(http).to receive(:request).and_yield(response)
    expect { provider.call(facts: { text: 'Fictional turn' }, language: 'en', mode: :compose) }
      .to raise_error(described_class::Error, 'invalid_output')
  end
end
