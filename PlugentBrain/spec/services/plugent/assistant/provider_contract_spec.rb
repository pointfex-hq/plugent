# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ProviderContract do
  let(:contract) { described_class }
  let(:tool_def) do
    contract::ToolDefinition.new(
      name: 'search_catalogue',
      description: 'Search visible shop products',
      parameters: {
        type: 'object',
        properties: { query: { type: 'string' } },
        required: ['query'],
        additionalProperties: false
      }
    )
  end
  let(:request) do
    contract.request(
      messages: [
        contract.system_message('You are a shop assistant.'),
        contract.user_message('Show me cotton panjabi')
      ],
      tools: [tool_def]
    )
  end

  describe 'Groq adapter' do
    let(:http) { instance_double(Net::HTTP).as_null_object }
    let(:logs) { StringIO.new }
    let(:provider) do
      Plugent::Assistant::Groq.new(key: 'synthetic-groq-secret-key', model: 'llama-3.3-70b-versatile', logger: Logger.new(logs))
    end

    before do
      allow(Net::HTTP).to receive(:new).with('api.groq.com', 443, nil).and_return(http)
    end

    it 'sends tool definitions and parses structured tool calls without exposing secrets or reasoning' do
      captured_body = nil
      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return(
        JSON.generate(
          model: 'llama-3.3-70b-versatile',
          choices: [{
            finish_reason: 'tool_calls',
            message: {
              role: 'assistant',
              content: nil,
              reasoning: 'private internal chain of thought',
              tool_calls: [{
                id: 'call_abc1',
                type: 'function',
                function: { name: 'search_catalogue', arguments: '{"query":"cotton panjabi"}' }
              }]
            }
          }],
          usage: { prompt_tokens: 90, completion_tokens: 35, completion_tokens_details: { reasoning_tokens: 15 } }
        )
      )
      allow(http).to receive(:request) do |req, &block|
        captured_body = JSON.parse(req.body)
        block.call(response)
      end

      result = provider.complete(request)

      expect(captured_body).to include('tool_choice' => 'auto')
      expect(captured_body['tools'].first.dig('function', 'name')).to eq('search_catalogue')
      expect(result).to have_attributes(
        tool_calls?: true, content: nil,
        usage: { input_tokens: 90, output_tokens: 20, thinking_tokens: 15, cached_input_tokens: nil }
      )
      expect(result.tool_calls.sole).to have_attributes(
        id: 'call_abc1', name: 'search_catalogue', arguments: { 'query' => 'cotton panjabi' }, malformed?: false
      )
      expect(logs.string).not_to include('synthetic-groq-secret-key', 'private internal chain of thought', 'cotton panjabi')
      expect(provider.inspect).not_to include('synthetic-groq-secret-key')
    end

    it 'flags malformed tool-call JSON arguments instead of crashing or executing them' do
      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return(
        JSON.generate(
          choices: [{
            finish_reason: 'tool_calls',
            message: {
              role: 'assistant',
              tool_calls: [{ id: 'call_bad', type: 'function', function: { name: 'search_catalogue', arguments: '{not-json' } }]
            }
          }]
        )
      )
      allow(http).to receive(:request).and_yield(response)

      result = provider.complete(request)
      expect(result.tool_calls.sole).to have_attributes(name: 'search_catalogue', arguments: nil, malformed?: true)
    end

    it 'fails clearly when tools are requested on a provider configured without tool capability' do
      no_tools_provider = Plugent::Assistant::Groq.new(
        key: 'synthetic-groq-secret-key', model: 'openai/gpt-oss-20b', supports_tools: false, logger: Logger.new(logs)
      )
      expect { no_tools_provider.complete(request) }
        .to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'provider_capability_unsupported')
    end

    it 'classifies 429, 503, timeouts, and invalid JSON safely without leaking keys' do
      quota = Net::HTTPTooManyRequests.new('1.1', '429', 'Too Many Requests')
      allow(quota).to receive(:body).and_return('synthetic-groq-secret-key')
      allow(http).to receive(:request).and_yield(quota)
      expect { provider.complete(request) }.to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'provider_quota')

      unavailable = Net::HTTPServiceUnavailable.new('1.1', '503', 'Unavailable')
      allow(unavailable).to receive(:body).and_return('synthetic-groq-secret-key')
      allow(http).to receive(:request).and_yield(unavailable)
      expect { provider.complete(request) }.to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'provider_unavailable')

      allow(http).to receive(:request).and_raise(Net::ReadTimeout, 'synthetic-groq-secret-key')
      expect { provider.complete(request) }.to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'provider_timeout')

      bad_json = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(bad_json).to receive(:body).and_return('not-json synthetic-groq-secret-key')
      allow(http).to receive(:request).and_yield(bad_json)
      expect { provider.complete(request) }.to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'invalid_output')

      expect(logs.string).not_to include('synthetic-groq-secret-key')
    end
  end

  describe 'OpenaiCompatible adapter' do
    let(:http) { instance_double(Net::HTTP).as_null_object }
    let(:logs) { StringIO.new }

    it 'S05-05 treats missing or invalid cached usage as unknown without subtracting from input' do
      adapter = Plugent::Assistant::OpenaiCompatible.allocate
      parse = lambda do |usage|
        adapter.send(:extract_completion_usage, { 'usage' => usage }, {})
      end
      valid = parse.call('prompt_tokens' => 40, 'completion_tokens' => 12,
                         'prompt_tokens_details' => { 'cached_tokens' => 15 })
      expect(valid).to include(input_tokens: 40, output_tokens: 12, cached_input_tokens: 15)
      [nil, -1, 41, '15'].each do |cached|
        usage = { 'prompt_tokens' => 40, 'completion_tokens' => 12 }
        usage['prompt_tokens_details'] = { 'cached_tokens' => cached } unless cached.nil?
        expect(parse.call(usage)).to include(input_tokens: 40, cached_input_tokens: nil)
      end
      expect(parse.call('prompt_tokens' => 40, 'prompt_tokens_details' => 'bad'))
        .to include(input_tokens: 40, cached_input_tokens: nil)
    end

    it 'distinguishes an empty completion from a missing message or refusal' do
      adapter = Plugent::Assistant::OpenaiCompatible.new(base_url: 'http://127.0.0.1:11434/v1', model: 'fictional', key: nil)
      parse = lambda do |message|
        adapter.send(:parse_completion, { 'choices' => [{ 'finish_reason' => 'stop', 'message' => message }] }, {})
      end
      expect(parse.call({ 'content' => nil }).content).to eq('')
      [nil, {}, { 'content' => nil, 'refusal' => 'Declined' }].each do |invalid|
        expect { parse.call(invalid) }.to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'invalid_output')
      end
    end

    it 'preserves all text fragments and rejects mixed, unsupported content' do
      adapter = Plugent::Assistant::OpenaiCompatible.allocate
      parts = [{ 'type' => 'text', 'text' => 'First ' }, { 'type' => 'output_text', 'text' => 'second' }]
      expect(adapter.send(:completion_text, parts)).to eq('First second')
      expect { adapter.send(:completion_text, parts + [{ 'type' => 'unsupported' }]) }
        .to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'invalid_output')
      expect(adapter.send(:parse_tool_arguments, '{"text":"first","text":"second"}')).to eq([nil, true])
    end

    it 'supports a local HTTP OpenAI-compatible endpoint such as Ollama without an API key' do
      allow(Net::HTTP).to receive(:new).with('127.0.0.1', 11_434, nil).and_return(http)
      provider = Plugent::Assistant::OpenaiCompatible.new(
        base_url: 'http://127.0.0.1:11434/v1', model: 'qwen3:8b', key: nil, logger: Logger.new(logs)
      )
      expect(provider).to be_configured

      expect(provider.send(:build_completion_request, request)['Connection']).to eq('close')

      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return(
        JSON.generate(
          model: 'qwen3:8b',
          choices: [{ finish_reason: 'stop', message: { role: 'assistant', content: 'We have cotton panjabis in stock.' } }],
          usage: { prompt_tokens: 40, completion_tokens: 12 }
        )
      )
      allow(http).to receive(:request).and_yield(response)

      result = provider.complete(request)
      expect(http).to have_received(:use_ssl=).with(false)
      expect(result).to be_final_text
      expect(result.content).to eq('We have cotton panjabis in stock.')
      expect(result.provider).to eq('openai_compatible')
    end
  end

  describe 'Gemini adapter' do
    let(:http) { instance_double(Net::HTTP).as_null_object }
    let(:logs) { StringIO.new }

    it 'translates tool schemas and parses functionCall responses while ignoring thought parts' do
      allow(Net::HTTP).to receive(:new).with('generativelanguage.googleapis.com', 443, nil).and_return(http)
      provider = Plugent::Assistant::Gemini.new(key: 'synthetic-gemini-key', model: 'gemini-2.5-flash', logger: Logger.new(logs))

      response = Net::HTTPOK.new('1.1', '200', 'OK')
      allow(response).to receive(:body).and_return(
        JSON.generate(
          modelVersion: 'gemini-2.5-flash',
          candidates: [{
            finishReason: 'STOP',
            content: {
              role: 'model',
              parts: [
                { thought: true, text: 'hidden thought' },
                { functionCall: { name: 'search_catalogue', args: { query: 'panjabi' } } }
              ]
            }
          }],
          usageMetadata: { promptTokenCount: 55, candidatesTokenCount: 15, thoughtsTokenCount: 8 }
        )
      )
      allow(http).to receive(:request).and_yield(response)

      result = provider.complete(request)
      expect(result).to be_tool_calls
      expect(result.content).to be_nil
      expect(result.tool_calls.sole).to have_attributes(
        name: 'search_catalogue', arguments: { 'query' => 'panjabi' }, malformed?: false
      )
      expect(logs.string).not_to include('synthetic-gemini-key', 'hidden thought')
    end
  end

  describe 'cached prompt tokens' do
    it 'reads OpenAI-shaped cached tokens and keeps a missing or inconsistent count unknown' do
      adapter = Plugent::Assistant::OpenaiCompatible.new(base_url: 'http://127.0.0.1:11434/v1', model: 'fictional', key: nil)
      read = ->(usage) { adapter.send(:extract_completion_usage, { 'usage' => usage }, {}) }

      reported = read.call({ 'prompt_tokens' => 3000, 'completion_tokens' => 40, 'prompt_tokens_details' => { 'cached_tokens' => 2816 } })
      expect(reported).to include(input_tokens: 3000, cached_input_tokens: 2816)
      expect(read.call({ 'prompt_tokens' => 3000, 'completion_tokens' => 40 })).to include(cached_input_tokens: nil)
      expect(read.call({ 'prompt_tokens' => 3000, 'prompt_tokens_details' => 'cached' })).to include(cached_input_tokens: nil)
      expect(read.call({ 'prompt_tokens' => 100, 'prompt_tokens_details' => { 'cached_tokens' => 101 } })).to include(cached_input_tokens: nil)
      expect(read.call({ 'prompt_tokens' => 100, 'prompt_tokens_details' => { 'cached_tokens' => -1 } })).to include(cached_input_tokens: nil)
    end

    it 'reads Gemini cachedContentTokenCount' do
      provider = Plugent::Assistant::Gemini.new(key: 'synthetic-gemini-key', model: 'gemini-2.5-flash')
      read = ->(usage) { provider.send(:extract_gemini_usage, { 'usageMetadata' => usage }, {}) }

      expect(read.call({ 'promptTokenCount' => 2000, 'candidatesTokenCount' => 30, 'cachedContentTokenCount' => 1024 }))
        .to include(input_tokens: 2000, cached_input_tokens: 1024)
      expect(read.call({ 'promptTokenCount' => 2000, 'candidatesTokenCount' => 30 })).to include(cached_input_tokens: nil)
    end
  end

  describe 'a per-turn system block before the buyer message' do
    let(:turn_request) do
      contract.request(messages: [
                         contract.system_message('Fixed rules. This shop is Kotha.'),
                         contract.user_message('earlier question'),
                         contract.system_message('This turn: detected bn.'),
                         contract.user_message('দাম কত?')
                       ])
    end

    it 'keeps it in place for OpenAI-compatible and Groq payloads' do
      adapter = Plugent::Assistant::OpenaiCompatible.new(base_url: 'http://127.0.0.1:11434/v1', model: 'fictional', key: nil)
      groq = Plugent::Assistant::Groq.new(key: 'synthetic-groq-secret-key', model: 'llama-3.3-70b-versatile')
      [adapter, groq].each do |provider|
        messages = provider.send(:completion_payload, turn_request)[:messages]
        expect(messages.pluck(:role)).to eq(%w[system user system user])
        expect(messages.first[:content]).to eq('Fixed rules. This shop is Kotha.')
      end
    end

    it 'merges it into the Gemini system instruction after the fixed rules' do
      provider = Plugent::Assistant::Gemini.new(key: 'synthetic-gemini-key', model: 'gemini-2.5-flash')
      body = provider.send(:gemini_completion_payload, turn_request)
      expect(body.dig(:systemInstruction, :parts, 0, :text)).to eq("Fixed rules. This shop is Kotha.\n\nThis turn: detected bn.")
      expect(body[:contents].pluck(:role)).to eq(%w[user user])
    end
  end

  describe 'ProviderConfig' do
    it 'does not promote the fallback when the selected primary is invalid' do
      with_modified_env(PLUGENT_LLM_PROVIDER: 'invalid', PLUGENT_LLM_FALLBACK_PROVIDER: 'groq',
                        GROQ_API_KEY: 'fixture', PLUGENT_GROQ_MODEL: 'openai/gpt-oss-20b') do
        expect(Plugent::Assistant::ProviderRouter.for_agent).not_to be_configured
      end
    end

    it 'switches providers and models purely through server-side ENV without code edits' do
      with_modified_env(
        PLUGENT_LLM_PROVIDER: 'groq',
        GROQ_API_KEY: 'synthetic-groq-key',
        PLUGENT_GROQ_MODEL: 'openai/gpt-oss-20b',
        PLUGENT_LLM_FALLBACK_PROVIDER: 'openai_compatible',
        PLUGENT_OPENAI_COMPATIBLE_BASE_URL: 'http://127.0.0.1:11434/v1',
        PLUGENT_OPENAI_COMPATIBLE_MODEL: 'llama3.2:latest'
      ) do
        router = Plugent::Assistant::ProviderRouter.for_agent
        expect(router).to be_configured
        expect(router).to be_supports_tools
        expect(router.model).to eq('openai/gpt-oss-20b')
      end

      with_modified_env(
        PLUGENT_LLM_PROVIDER: 'openai_compatible',
        PLUGENT_OPENAI_COMPATIBLE_BASE_URL: 'http://127.0.0.1:11434/v1',
        PLUGENT_OPENAI_COMPATIBLE_MODEL: 'qwen3:8b',
        PLUGENT_LLM_FALLBACK_PROVIDER: nil
      ) do
        router = Plugent::Assistant::ProviderRouter.for_agent
        expect(router).to be_configured
        expect(router.model).to eq('qwen3:8b')
      end
    end
  end

  describe 'ProviderRouter#complete' do
    let(:now) { [100.0] }

    let(:fallback_router) do
      Plugent::Assistant::ProviderRouter.new(providers: [groq, compatible], circuit: Plugent::Assistant::ProviderCircuit.new)
    end
    let(:compatible) do
      Plugent::Assistant::OpenaiCompatible.new(key: 'synthetic', base_url: 'https://api.example.com/v1', model: 'custom-model')
    end
    let(:groq) { Plugent::Assistant::Groq.new(key: 'synthetic', model: 'openai/gpt-oss-20b') }
    let(:compatible_url) { 'https://api.example.com/v1/chat/completions' }
    let(:groq_url) { 'https://api.groq.com/openai/v1/chat/completions' }

    it 'fails over on fast 429/503 and raises provider_capability_unsupported when no provider supports tools' do
      no_tools = Plugent::Assistant::Groq.new(key: 'k', model: 'm', supports_tools: false)
      unsupported_router = Plugent::Assistant::ProviderRouter.new(
        providers: [no_tools], circuit: Plugent::Assistant::ProviderCircuit.new, clock: -> { now.first }
      )
      expect { unsupported_router.complete(request) }
        .to raise_error(Plugent::Assistant::ProviderAdapter::Error, 'provider_capability_unsupported')

      primary = instance_double(Plugent::Assistant::Groq, configured?: true, supports_tools?: true,
                                                          provider_name: 'groq', model: 'm1', timeout_seconds: 10.0)
      fallback = instance_double(Plugent::Assistant::OpenaiCompatible, configured?: true, supports_tools?: true,
                                                                       provider_name: 'openai_compatible', model: 'm2', timeout_seconds: 10.0)
      allow(primary).to receive(:complete) do
        now[0] += 0.2
        raise Plugent::Assistant::ProviderAdapter::Error.new('provider_quota', { http_status: 429 })
      end
      fallback_response = contract::Response.new(
        content: 'Fallback answer', tool_calls: [], finish_reason: 'stop',
        usage: { input_tokens: 10, output_tokens: 5, thinking_tokens: 0 },
        provider: 'openai_compatible', model: 'm2', model_version: 'm2', telemetry: { http_status: 200 }
      )
      allow(fallback).to receive(:complete).and_return(fallback_response)

      router = Plugent::Assistant::ProviderRouter.new(
        providers: [primary, fallback], circuit: Plugent::Assistant::ProviderCircuit.new, clock: -> { now.first }
      )
      response = router.complete(request)
      expect(response.content).to eq('Fallback answer')
      expect(response.telemetry[:attempts].size).to eq(2)
    end

    it 'reserves for each attempted provider before dispatch and stops on a rejected fallback reservation' do
      stub_request(:post, groq_url).to_return(status: 503)
      fallback = stub_request(:post, compatible_url)
      reservations = []
      with_modified_env(
        PLUGENT_OPENAI_COMPATIBLE_RATES_MODEL: 'custom-model',
        PLUGENT_OPENAI_COMPATIBLE_INPUT_RATE_USD_PER_M: '0.50',
        PLUGENT_OPENAI_COMPATIBLE_OUTPUT_RATE_USD_PER_M: '1.50'
      ) do
        expect do
          fallback_router.complete(request) do |microusd|
            reservations << microusd
            raise Plugent::Assistant::ReplyBudget::Rejected, 'shop_quota_exceeded' if reservations.size == 2
          end
        end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'shop_quota_exceeded')
      end

      expect(reservations.size).to eq(2)
      expect(reservations.first).to be_positive
      expect(reservations.last).to be > reservations.first
      expect(fallback).not_to have_been_requested
    end

    it 'rejects missing paid pricing without calling the endpoint and accepts an explicit zero-rate local setup' do
      endpoint = stub_request(:post, compatible_url).to_return(body: {
        choices: [{ finish_reason: 'stop', message: { content: 'Answer' } }]
      }.to_json)
      expect { compatible.complete(request) { raise 'should not reserve' } }
        .to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured')
      expect(endpoint).not_to have_been_requested

      with_modified_env(
        PLUGENT_OPENAI_COMPATIBLE_RATES_MODEL: 'custom-model',
        PLUGENT_OPENAI_COMPATIBLE_INPUT_RATE_USD_PER_M: '0',
        PLUGENT_OPENAI_COMPATIBLE_OUTPUT_RATE_USD_PER_M: '0'
      ) do
        expect(compatible.complete(request) { |reserved| expect(reserved).to eq(0) }.content).to eq('Answer')
        switched = Plugent::Assistant::OpenaiCompatible.new(key: 'synthetic', base_url: 'https://api.example.com/v1', model: 'other-model')
        expect { switched.complete(request) { raise 'should not reserve' } }
          .to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured')
      end
      expect(endpoint).to have_been_requested.once
    end
  end
end
