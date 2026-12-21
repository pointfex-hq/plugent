# frozen_string_literal: true

class Plugent::Assistant::Gemini < Plugent::Assistant::ProviderAdapter
  NAME = 'gemini'
  HOST = 'generativelanguage.googleapis.com'
  DEFAULT_BASE_URL = 'https://generativelanguage.googleapis.com/v1beta'
  RATES = {
    'gemini-3.1-flash-lite' => [BigDecimal('0.25'), BigDecimal('1.50')],
    'gemini-2.5-flash' => [BigDecimal('0.30'), BigDecimal('2.50')]
  }.freeze
  VERSION = 2
  THINKING_LEVEL = 'MINIMAL'
  MAX_OUTPUT_TOKENS = 256
  TOOL_MODELS = %w[gemini-2.5-flash gemini-2.5-flash-lite].freeze

  def initialize(key: ENV.fetch('GEMINI_API_KEY', nil), model: ENV.fetch('PLUGENT_GEMINI_MODEL', nil),
                 base_url: ENV.fetch('PLUGENT_GEMINI_BASE_URL', DEFAULT_BASE_URL),
                 logger: Rails.logger, **options)
    super(key: key, model: model, base_url: base_url, logger: logger,
          require_key: options.fetch(:require_key, true), **options.except(:require_key))
  end

  def supports_tools?
    super && TOOL_MODELS.include?(model)
  end

  private

  def build_request(facts, language, mode)
    request = Net::HTTP::Post.new("#{base_path}/models/#{model}:generateContent")
    request['x-goog-api-key'] = @key
    request['Content-Type'] = 'application/json'
    request.body = JSON.generate(payload(facts, language, mode))
    request
  end

  def payload(facts, language, mode)
    {
      systemInstruction: { parts: [{ text: PROMPTS.fetch(mode) }] },
      contents: [{ parts: [{ text: JSON.generate(language: language, facts: facts) }] }],
      generationConfig: {
        candidateCount: 1, maxOutputTokens: mode == :drafts ? 768 : MAX_OUTPUT_TOKENS, thinkingConfig: { thinkingLevel: THINKING_LEVEL },
        responseMimeType: 'application/json', responseSchema: schema_for(mode)
      }
    }
  end

  def parse(data, trace, _mode)
    candidate = Array(data['candidates']).first || {}
    usage = data['usageMetadata'].is_a?(Hash) ? data['usageMetadata'] : {}
    trace[:input_tokens] = count(usage['promptTokenCount'])
    trace[:output_tokens] = count(usage['candidatesTokenCount'])
    trace[:thinking_tokens] = count(usage.fetch('thoughtsTokenCount', 0)) unless usage.empty?
    {
      output: complete_text(candidate),
      version: data['modelVersion'], input: trace[:input_tokens],
      output_tokens: trace[:output_tokens], thinking: trace[:thinking_tokens]
    }
  end

  def complete_text(candidate)
    return unless candidate['finishReason'] == 'STOP'

    parts = Array(candidate.dig('content', 'parts')).reject { |part| part['thought'] == true }
    parts.first['text'] if parts.one?
  end

  def build_completion_request(request)
    http_request = Net::HTTP::Post.new("#{base_path}/models/#{model}:generateContent")
    http_request['x-goog-api-key'] = @key
    http_request['Content-Type'] = 'application/json'
    http_request.body = JSON.generate(gemini_completion_payload(request))
    http_request
  end

  def gemini_completion_payload(request)
    body = {
      contents: gemini_contents(request.messages),
      generationConfig: gemini_generation_config(request)
    }
    system_prompt = gemini_system_prompt(request.messages)
    body[:systemInstruction] = { parts: [{ text: system_prompt }] } if system_prompt
    body[:tools] = gemini_tools(request.tools) if request.tools.any?
    body
  end

  def gemini_system_prompt(messages)
    texts = messages.select { |msg| msg.role == 'system' }.map(&:content).reject(&:blank?)
    texts.join("\n\n").presence
  end

  def gemini_contents(messages)
    messages.reject { |msg| msg.role == 'system' }.map { |msg| serialize_gemini_message(msg) }
  end

  def gemini_generation_config(request)
    config = {
      candidateCount: 1,
      maxOutputTokens: request.max_output_tokens || max_output_tokens,
      temperature: request.temperature.nil? ? 0 : request.temperature
    }
    config[:thinkingConfig] = { thinkingBudget: 0 } if TOOL_MODELS.include?(model)
    config
  end

  def gemini_tools(tools)
    declarations = tools.map { |tool| { name: tool.name, description: tool.description, parameters: tool.parameters } }
    [{ functionDeclarations: declarations }]
  end

  def serialize_gemini_message(message)
    case message.role
    when 'user'
      { role: 'user', parts: [{ text: message.content.to_s }] }
    when 'assistant'
      parts = []
      parts << { text: message.content } if message.content.present?
      message.tool_calls.each { |call| parts << { functionCall: { name: call.name, args: call.arguments || {} } } }
      { role: 'model', parts: parts }
    when 'tool'
      { role: 'user', parts: [{ functionResponse: { name: message.name, response: parse_tool_response_hash(message.content) } }] }
    else
      raise Error, 'invalid_output'
    end
  end

  def parse_tool_response_hash(content)
    parsed = JSON.parse(content.to_s)
    parsed.is_a?(Hash) ? parsed : { result: parsed }
  rescue JSON::ParserError
    { result: content.to_s }
  end

  def parse_completion(data, trace)
    candidate = extract_gemini_candidate(data)
    text_parts, tool_calls = extract_gemini_parts(visible_gemini_parts(candidate))
    usage = extract_gemini_usage(data, trace)
    finish_reason = normalize_gemini_finish_reason(candidate['finishReason'], tool_calls)
    content = text_parts.join.presence
    raise Error, 'invalid_output' if content.nil? && tool_calls.empty? && finish_reason == 'stop'

    Plugent::Assistant::ProviderContract::Response.new(
      content: content, tool_calls: tool_calls.freeze, finish_reason: finish_reason,
      usage: usage, provider: provider_name, model: model, model_version: data['modelVersion'], telemetry: trace
    )
  end

  def extract_gemini_candidate(data)
    candidate = data.is_a?(Hash) && data['candidates'].is_a?(Array) ? data['candidates'].first : nil
    raise Error, 'invalid_output' unless candidate.is_a?(Hash)

    candidate
  end

  def visible_gemini_parts(candidate)
    Array(candidate.dig('content', 'parts')).reject { |part| part.is_a?(Hash) && part['thought'] == true }
  end

  def extract_gemini_parts(parts)
    texts = []
    calls = []
    parts.each do |part|
      raise Error, 'invalid_output' unless part.is_a?(Hash)

      texts << part['text'] if part['text'].is_a?(String)
      calls << build_gemini_tool_call(part['functionCall'], calls.size) if part['functionCall']
    end
    [texts, calls]
  end

  def build_gemini_tool_call(raw_call, index)
    raise Error, 'invalid_output' unless raw_call.is_a?(Hash) && raw_call['name'].is_a?(String) && raw_call['name'].present?

    raw_args = raw_call['args']
    parsed_args, malformed = normalize_gemini_args(raw_args)
    Plugent::Assistant::ProviderContract::ToolCall.new(
      id: raw_call['id'].presence || "gemini_call_#{index + 1}",
      name: raw_call['name'], arguments: parsed_args, raw_arguments: raw_args, malformed: malformed
    )
  end

  def normalize_gemini_args(raw_args)
    return [{}, false] if raw_args.nil?
    return [raw_args, false] if raw_args.is_a?(Hash)

    [nil, true]
  end

  def extract_gemini_usage(data, trace)
    usage = data['usageMetadata'].is_a?(Hash) ? data['usageMetadata'] : {}
    input_tokens = count(usage['promptTokenCount'])
    output_tokens = count(usage['candidatesTokenCount'])
    thinking_tokens = count(usage.fetch('thoughtsTokenCount', 0)) unless usage.empty?
    cached = Plugent::Assistant::ProviderContract.cached_tokens(usage['cachedContentTokenCount'], input_tokens)
    counts = { input_tokens: input_tokens, output_tokens: output_tokens, thinking_tokens: thinking_tokens, cached_input_tokens: cached }
    trace.merge!(counts)
    counts
  end

  def normalize_gemini_finish_reason(raw, tool_calls)
    return 'tool_calls' if tool_calls.any?

    case raw.to_s
    when 'STOP' then 'stop'
    when 'MAX_TOKENS' then 'length'
    else raw.to_s.downcase.presence || 'stop'
    end
  end
end
