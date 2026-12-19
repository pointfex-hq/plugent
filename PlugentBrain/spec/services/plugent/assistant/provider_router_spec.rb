# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ProviderRouter do
  # This fake has the same interface as both transport adapters.
  let(:fake_provider) do
    klass = Struct.new(:model, :handler, :calls, keyword_init: true) do
      def configured?
        true
      end

      def rates
        [BigDecimal('0.17'), BigDecimal('0.36')]
      end

      def call(**options)
        calls << options
        handler.call
      end
    end
    klass.const_set(:NAME, 'fake')
    klass.const_set(:MAX_OUTPUT_TOKENS, 512)
    klass
  end

  let(:now) { [100.0] }
  let(:ready) { { output: '{"style":"warm"}', input: 100, output_tokens: 20, thinking: 1, telemetry: { http_status: 200 } } }
  let(:primary) { fake_provider.new(model: 'primary', handler: -> { ready }, calls: []) }
  let(:secondary) { fake_provider.new(model: 'secondary', handler: -> { ready }, calls: []) }
  let(:router) { described_class.new(providers: [primary, secondary], circuit: Plugent::Assistant::ProviderCircuit.new, clock: -> { now.first }) }
  let(:question) { { facts: { text: 'fictional' }, language: 'en', mode: :wording } }

  [429, 503].each do |status|
    it "allows a second attempt after a fast HTTP #{status} refusal under the original deadline" do
      primary.handler = lambda do
        now[0] += 0.4
        raise described_class::Error.new('rejected', { http_status: status })
      end
      answer = router.call(**question)
      expect(answer).to include(model: 'secondary', cost_usd: BigDecimal('0.00002456'))
      expect(answer.dig(:telemetry, :attempts)).to match([include(http_status: status), include(http_status: 200)])
      expect(primary.calls.sole.fetch(:deadline)).to eq(105.0)
      expect(secondary.calls.sole.fetch(:deadline)).to eq(105.0)
    end
  end

  %w[provider_timeout invalid_output].each do |reason|
    it "returns #{reason} without attempting another provider" do
      primary.handler = -> { raise described_class::Error, reason }
      expect { router.call(**question) }.to raise_error(described_class::Error, reason)
      expect(secondary.calls).to be_empty
    end
  end

  it 'returns a single failed result when both configured providers are down' do
    [primary, secondary].each { |provider| provider.handler = -> { raise described_class::Error.new('provider_unavailable', { http_status: 503 }) } }

    expect { router.call(**question) }.to raise_error(described_class::Error, 'provider_unavailable') do |error|
      expect(error.telemetry.fetch(:attempts).map { |attempt| attempt.fetch(:http_status) }).to eq([503, 503])
    end
  end

  it 'does not fail over after a slow rejection' do
    primary.handler = lambda do
      now[0] += 1.01
      raise described_class::Error.new('provider_quota', { http_status: 429 })
    end
    expect { router.call(**question) }.to raise_error(described_class::Error, 'provider_quota')
    expect(secondary.calls).to be_empty
  end

  it 'opens the provider circuit after three failures and probes once after cooldown' do
    primary.handler = -> { raise described_class::Error.new('provider_unavailable', { http_status: 503 }) }
    3.times { router.call(**question) }
    expect(router.call(**question)).to include(model: 'secondary')
    expect(primary.calls.size).to eq(3)

    now[0] += 31
    primary.handler = -> { ready }
    expect(router.call(**question)).to include(model: 'primary')
    expect(primary.calls.size).to eq(4)
  end

  it 'treats model selection as explicit configuration and Groq credentials alone do not activate it' do
    with_modified_env GEMINI_API_KEY: nil, PLUGENT_GEMINI_MODEL: nil, GROQ_API_KEY: 'fixture',
                      PLUGENT_GROQ_MODEL: 'openai/gpt-oss-20b', PLUGENT_PRIMARY_PROVIDER: nil, PLUGENT_FALLBACK_PROVIDER: nil do
      expect(described_class.configured).not_to be_configured
    end
  end
end
