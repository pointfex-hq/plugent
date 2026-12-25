# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::LlmProfileRegistry do
  let(:request) do
    Plugent::Assistant::ProviderContract.request(
      messages: [Plugent::Assistant::ProviderContract.user_message('Price of PNJ-101?')],
      tools: [Plugent::Assistant::ProviderContract::ToolDefinition.new(
        name: 'get_product_details', description: 'Lookup',
        parameters: { type: 'object', properties: {}, additionalProperties: false }
      )]
    )
  end

  def with_env(overrides)
    previous = overrides.keys.index_with { |k| ENV.fetch(k, nil) }
    overrides.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end

  it 'applies bounded environment limits to the Stage F default profile and its fingerprint' do
    with_env('PLUGENT_LLM_PROFILES_JSON' => nil, 'PLUGENT_LLM_PROVIDER' => 'openai_compatible',
             'PLUGENT_OPENAI_COMPATIBLE_MODEL' => 'test-model', 'PLUGENT_LLM_TIMEOUT_SECONDS' => '15',
             'PLUGENT_LLM_MAX_OUTPUT_TOKENS' => '300') do
      profile = described_class.new.default_profile
      expect(profile.timeout_seconds).to eq(15)
      expect(profile.max_output_tokens).to eq(300)
      with_env('PLUGENT_LLM_TIMEOUT_SECONDS' => '999') do
        changed = described_class.new.default_profile
        expect(changed.timeout_seconds).to eq(60)
        expect(changed.fingerprint).not_to eq(profile.fingerprint)
      end
    end
  end

  it 'reads an optional cached input rate for the rated model without changing fingerprints that have none', :aggregate_failures do
    base = { 'PLUGENT_LLM_PROFILES_JSON' => nil, 'PLUGENT_LLM_PROVIDER' => 'openai_compatible',
             'PLUGENT_OPENAI_COMPATIBLE_MODEL' => 'laguna-xs-2-1', 'PLUGENT_OPENAI_COMPATIBLE_RATES_MODEL' => 'laguna-xs-2-1',
             'PLUGENT_OPENAI_COMPATIBLE_INPUT_RATE_USD_PER_M' => '0.40', 'PLUGENT_OPENAI_COMPATIBLE_OUTPUT_RATE_USD_PER_M' => '1.60',
             'PLUGENT_OPENAI_COMPATIBLE_CACHED_INPUT_RATE_USD_PER_M' => '' }
    profiles = [nil, '0.10', '0.50'].to_h do |cached|
      with_env(base.merge('PLUGENT_OPENAI_COMPATIBLE_CACHED_INPUT_RATE_USD_PER_M' => cached)) { [cached, described_class.new.default_profile] }
    end
    plain = profiles[nil]
    expect(plain.cached_input_rate_usd_per_m).to be_nil
    expect(plain.to_public_h).to include(cached_input_rate_usd_per_m: nil)
    canonical = { key: plain.key, provider: plain.provider, model: plain.model, base_url: plain.base_url,
                  credential_alias: plain.credential_alias, data_scope: plain.data_scope, supports_tools: plain.supports_tools,
                  revision: plain.revision, free_tier: plain.free_tier, input_rate_usd_per_m: '0.4', output_rate_usd_per_m: '1.6',
                  max_output_tokens: plain.max_output_tokens, timeout_seconds: plain.timeout_seconds }
    expect(plain.fingerprint).to eq(Digest::SHA256.hexdigest(JSON.generate(canonical)))
    expect(profiles['0.10'].cached_input_rate_usd_per_m).to eq(BigDecimal('0.10'))
    expect(profiles['0.10'].fingerprint).not_to eq(plain.fingerprint)
    expect(profiles['0.50'].cached_input_rate_usd_per_m).to eq(BigDecimal('0.50'))
    eligible = lambda do |cached|
      Plugent::Assistant::LlmProfile.new(key: 'cached', provider: 'openai_compatible', model: 'laguna-xs-2-1',
                                         base_url: 'https://api.example.test/v1', input_rate_usd_per_m: '0.40',
                                         output_rate_usd_per_m: '1.60', cached_input_rate_usd_per_m: cached)
                                    .validate_eligibility!(approved_hosts: ['api.example.test'])
    end
    expect(eligible.call('0.10')).to be(true)
    expect { eligible.call('0.50') }.to raise_error(Plugent::Assistant::LlmProfile::EligibilityError, 'provider_pricing_unconfigured')
    with_env(base.merge('PLUGENT_OPENAI_COMPATIBLE_CACHED_INPUT_RATE_USD_PER_M' => '0.10',
                        'PLUGENT_OPENAI_COMPATIBLE_RATES_MODEL' => 'other-model')) do
      expect(described_class.new.default_profile.cached_input_rate_usd_per_m).to be_nil
    end
  end

  it 'fixture-tests Groq, Gemini, and OpenAI-compatible profiles through single-route routers without legacy fallback' do
    env = {
      'SYN_GROQ_KEY' => 'synthetic-groq-secret',
      'SYN_GEMINI_KEY' => 'synthetic-gemini-secret',
      'SYN_COMPAT_KEY' => 'synthetic-compat-secret',
      'PLUGENT_APPROVED_LLM_HOSTS' => 'compat.plugent.test'
    }
    profiles = [
      Plugent::Assistant::LlmProfile.new(
        key: 'groq-eco', provider: 'groq', model: 'openai/gpt-oss-20b',
        base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_GROQ_KEY',
        input_rate_usd_per_m: '0.075', output_rate_usd_per_m: '0.30'
      ),
      Plugent::Assistant::LlmProfile.new(
        key: 'gemini-bal', provider: 'gemini', model: 'gemini-2.5-flash-lite',
        base_url: 'https://generativelanguage.googleapis.com/v1beta', credential_alias: 'SYN_GEMINI_KEY',
        input_rate_usd_per_m: '0.10', output_rate_usd_per_m: '0.40'
      ),
      Plugent::Assistant::LlmProfile.new(
        key: 'compat-local', provider: 'openai_compatible', model: 'qwen-test',
        base_url: 'https://compat.plugent.test/v1', credential_alias: 'SYN_COMPAT_KEY',
        input_rate_usd_per_m: '0.05', output_rate_usd_per_m: '0.15'
      )
    ]

    with_env(env) do
      registry = described_class.new(profiles: profiles)
      stub_request(:post, 'https://api.groq.com/openai/v1/chat/completions').to_return(
        body: { choices: [{ finish_reason: 'stop', message: { content: 'Groq OK' } }], usage: { prompt_tokens: 10, completion_tokens: 5 } }.to_json
      )
      stub_request(:post, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent').to_return(
        body: {
          candidates: [{ finishReason: 'STOP', content: { parts: [{ text: 'Gemini OK' }] } }],
          usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5 }
        }.to_json
      )
      stub_request(:post, 'https://compat.plugent.test/v1/chat/completions').to_return(
        body: { choices: [{ finish_reason: 'stop', message: { content: 'Compat OK' } }], usage: { prompt_tokens: 10, completion_tokens: 5 } }.to_json
      )

      %w[groq-eco gemini-bal compat-local].each do |key|
        profile = registry.fetch(key)
        expect(profile.to_public_h.to_s).not_to include('synthetic-')
        router = registry.build_router(profile, circuit: Plugent::Assistant::ProviderCircuit.new)
        response = router.complete(request)
        expect(response.content).to include('OK')
      end
    end
  end

  it 'rejects unapproved destinations, unsupported tool capability, unpriced models, and live data on fictional_only profiles' do
    with_env('SYN_KEY' => 'synthetic-secret', 'PLUGENT_APPROVED_LLM_HOSTS' => '') do
      registry = described_class.new(profiles: [])
      bad_host = Plugent::Assistant::LlmProfile.new(
        key: 'bad-host', provider: 'openai_compatible', model: 'm1',
        base_url: 'https://unapproved.example.com/v1', credential_alias: 'SYN_KEY',
        input_rate_usd_per_m: '0.1', output_rate_usd_per_m: '0.2'
      )
      no_tools = Plugent::Assistant::LlmProfile.new(
        key: 'no-tools', provider: 'groq', model: 'openai/gpt-oss-20b',
        base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_KEY',
        supports_tools: false, input_rate_usd_per_m: '0.1', output_rate_usd_per_m: '0.2'
      )
      unpriced = Plugent::Assistant::LlmProfile.new(
        key: 'unpriced', provider: 'groq', model: 'openai/gpt-oss-20b',
        base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_KEY'
      )
      fictional = Plugent::Assistant::LlmProfile.new(
        key: 'fictional', provider: 'groq', model: 'openai/gpt-oss-20b',
        base_url: 'https://api.groq.com/openai/v1', credential_alias: 'SYN_KEY',
        data_scope: 'fictional_only', input_rate_usd_per_m: '0.1', output_rate_usd_per_m: '0.2'
      )

      expect { registry.build_router(bad_host) }.to raise_error(Plugent::Assistant::LlmProfile::EligibilityError, 'unapproved_destination')
      expect { registry.build_router(no_tools, require_tools: true) }
        .to raise_error(Plugent::Assistant::LlmProfile::EligibilityError, 'provider_capability_unsupported')
      expect { registry.build_router(unpriced) }.to raise_error(Plugent::Assistant::LlmProfile::EligibilityError, 'provider_pricing_unconfigured')
      expect { registry.build_router(fictional, data_class: 'live_buyer') }
        .to raise_error(Plugent::Assistant::LlmProfile::EligibilityError, 'data_scope_denied')
    end
  end

  it 'disables fallback routing when allow_fallback is false even on fast 429 rejections' do
    primary = Plugent::Assistant::Groq.new(key: 'k1', model: 'openai/gpt-oss-20b')
    secondary = Plugent::Assistant::Gemini.new(key: 'k2', model: 'gemini-2.5-flash-lite')
    groq_stub = stub_request(:post, 'https://api.groq.com/openai/v1/chat/completions').to_return(status: 429, body: '{}')
    gemini_stub = stub_request(:post, 'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash-lite:generateContent')
                  .to_return(body: '{}')

    router = Plugent::Assistant::ProviderRouter.new(
      providers: [primary, secondary], circuit: Plugent::Assistant::ProviderCircuit.new, allow_fallback: false
    )
    expect { router.complete(request) }.to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'provider_quota')
    expect(groq_stub).to have_been_requested.once
    expect(gemini_stub).not_to have_been_requested
  end
end
