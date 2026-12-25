# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ProviderAdapter do
  shared_examples 'a structured provider' do
    let(:http) { instance_double(Net::HTTP).as_null_object }
    let(:logs) { StringIO.new }
    let(:provider) { adapter.new(key: 'synthetic-credential-marker', model: adapter::RATES.keys.first, logger: Logger.new(logs)) }
    let(:input) do
      contract = Plugent::Assistant::ProviderContract
      contract.request(messages: [contract.user_message('Fictional input to omit from logs')], tools: [])
    end

    before do
      allow(Net::HTTP).to receive(:new).with(adapter::HOST, 443, nil).and_return(http)
    end

    it 'returns structured output and normalized usage without logging the key or payload' do
      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return(JSON.generate(envelope))
      allow(http).to receive(:request).and_yield(response)

      result = provider.complete(input)
      expect(result.content).to eq('{"style":"warm"}')
      expect(result.usage).to include(input_tokens: 21, output_tokens: 7, thinking_tokens: 4)
      expect(result.telemetry).to include(http_status: 200, total_ms: be_a(Integer))
      expect(logs.string).not_to include('synthetic-credential-marker', 'Fictional input', '{"style":"warm"}')
      expect(http).to have_received(:max_retries=).with(0)
    end

    it 'returns usage separately for a truncated response and marks the result incomplete' do
      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return(JSON.generate(truncated))
      allow(http).to receive(:request).and_yield(response)

      result = provider.complete(input)
      expect(result.finish_reason).to eq('length')
      expect(result.usage).to include(input_tokens: 21)
      expect(logs.string).not_to include('Fictional input', 'synthetic-credential-marker')
    end

    it 'classifies HTTP 429 and 503 as explicit rejections without logging response bodies' do
      quota = Net::HTTPTooManyRequests.new('1.1', '429', 'Limit')
      unavailable = Net::HTTPServiceUnavailable.new('1.1', '503', 'Capacity')
      allow(quota).to receive(:body).and_return('synthetic-credential-marker')
      allow(unavailable).to receive(:body).and_return('synthetic-credential-marker')
      [[quota, 'provider_quota'], [unavailable, 'provider_unavailable']].each do |response, reason|
        allow(http).to receive(:request).and_yield(response)
        expect { provider.complete(input) }.to raise_error(described_class::Error, reason) do |error|
          expect(error.telemetry).to include(http_status: response.code.to_i, total_ms: be_a(Integer))
        end
      end
      expect(logs.string).not_to include('synthetic-credential-marker')
    end

    it 'does not expose timeout exception contents' do
      allow(http).to receive(:request).and_raise(Net::ReadTimeout, 'synthetic-credential-marker')
      expect { provider.complete(input) }.to raise_error(described_class::Error, 'provider_timeout') do |error|
        expect(error.cause).to be_nil
      end
      expect(logs.string).not_to include('synthetic-credential-marker')
    end

    it 'rejects malformed JSON without preserving its contents' do
      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return('!synthetic-credential-marker')
      allow(http).to receive(:request).and_yield(response)
      expect { provider.complete(input) }.to raise_error(described_class::Error, 'invalid_output')
      expect(logs.string).not_to include('synthetic-credential-marker')
    end

    it 'classifies synthetic HTTP 400 separately from 429 and maps arbitrary or echoed error bodies to unknown' do
      marker = 'MARKER-P25A-9F7C2E'
      bad_request = Net::HTTPBadRequest.new('1.1', '400', 'Bad Request')
      allow(bad_request).to receive(:body).and_return(
        JSON.generate(error: { code: 'tool_use_failed', type: 'invalid_request_error', message: "Echoed #{marker}" })
      )
      allow(http).to receive(:request).and_yield(bad_request)

      expect { provider.complete(input) }.to raise_error(described_class::Error, 'provider_unavailable') do |error|
        expect(error.telemetry).to include(
          http_status: 400, stage: 'http_exchange', failure_class: 'bad_request', provider_error_code: 'tool_use_failed'
        )
        expect(error.telemetry.to_json).not_to include(marker)
      end

      echoed = Net::HTTPBadRequest.new('1.1', '400', 'Bad Request')
      allow(echoed).to receive(:body).and_return(JSON.generate(error: { code: marker, message: "#{marker} #{'x' * 6000}" }))
      allow(http).to receive(:request).and_yield(echoed)

      expect { provider.complete(input) }.to raise_error(described_class::Error, 'provider_unavailable') do |error|
        expect(error.telemetry).to include(
          http_status: 400, stage: 'http_exchange', failure_class: 'bad_request', provider_error_code: 'unknown'
        )
      end
      expect(logs.string).not_to include(marker, 'Echoed')
    end
  end

  context 'with Gemini' do
    let(:adapter) { Plugent::Assistant::Gemini }
    let(:candidate) { { 'finishReason' => 'STOP', 'content' => { 'parts' => [{ 'text' => '{"style":"warm"}' }] } } }
    let(:envelope) do
      { 'candidates' => [candidate], 'usageMetadata' => { 'promptTokenCount' => 21, 'candidatesTokenCount' => 7, 'thoughtsTokenCount' => 4 } }
    end
    let(:truncated) { envelope.merge('candidates' => [candidate.merge('finishReason' => 'MAX_TOKENS')]) }

    it_behaves_like 'a structured provider'
  end

  context 'with Groq' do
    let(:adapter) { Plugent::Assistant::Groq }
    let(:choice) { { 'finish_reason' => 'stop', 'message' => { 'content' => '{"style":"warm"}' } } }
    let(:envelope) do
      usage = { 'prompt_tokens' => 21, 'completion_tokens' => 11, 'completion_tokens_details' => { 'reasoning_tokens' => 4 } }
      { 'choices' => [choice], 'usage' => usage }
    end
    let(:truncated) { envelope.merge('choices' => [choice.merge('finish_reason' => 'length')]) }

    it_behaves_like 'a structured provider'
  end
end
