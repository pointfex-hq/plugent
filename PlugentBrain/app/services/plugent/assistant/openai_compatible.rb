# frozen_string_literal: true

class Plugent::Assistant::OpenaiCompatible < Plugent::Assistant::ProviderAdapter
  NAME = 'openai_compatible'
  HOST = nil
  DEFAULT_BASE_URL = nil
  RATES = {}.freeze
  THINKING_LEVEL = nil
  MAX_OUTPUT_TOKENS = 512

  def initialize(key: ENV.fetch('PLUGENT_OPENAI_COMPATIBLE_API_KEY', nil),
                 model: ENV.fetch('PLUGENT_OPENAI_COMPATIBLE_MODEL', nil),
                 base_url: ENV.fetch('PLUGENT_OPENAI_COMPATIBLE_BASE_URL', nil),
                 logger: Rails.logger, **options)
    super(key: key, model: model, logger: logger, base_url: base_url,
          require_key: options.fetch(:require_key, false), **options.except(:require_key))
  end

  private

  def build_completion_request(request)
    http_request = Net::HTTP::Post.new("#{base_path}/chat/completions")
    http_request['Authorization'] = "Bearer #{@key}" if @key.present?
    http_request['Content-Type'] = 'application/json'
    # Each call owns its connection; EOF-delimited gateways must close it after the reply.
    http_request['Connection'] = 'close'
    http_request.body = JSON.generate(completion_payload(request))
    http_request
  end

  def completion_payload(request)
    body = {
      model: model,
      temperature: request.temperature.nil? ? 0 : request.temperature,
      messages: request.messages.map { |message| serialize_message(message) }
    }.merge(completion_payload_extras(request))

    if request.tools.any?
      body[:tools] = request.tools.map { |tool| serialize_tool(tool) }
      body[:tool_choice] = 'auto'
    end
    body
  end

  def completion_payload_extras(request)
    { max_tokens: request.max_output_tokens || max_output_tokens }
  end

  def serialize_message(message)
    case message.role
    when 'system', 'user'
      { role: message.role, content: message.content.to_s }
    when 'assistant'
      serialize_assistant_message(message)
    when 'tool'
      { role: 'tool', tool_call_id: message.tool_call_id.to_s, name: message.name.to_s, content: message.content.to_s }
    else
      raise Error, 'invalid_output'
    end
  end

  def serialize_assistant_message(message)
    payload = { role: 'assistant' }
    payload[:content] = message.content unless message.content.nil?
    if message.tool_calls.any?
      payload[:tool_calls] = message.tool_calls.map do |call|
        args = call.raw_arguments.is_a?(String) ? call.raw_arguments : JSON.generate(call.arguments || {})
        { id: call.id, type: 'function', function: { name: call.name, arguments: args } }
      end
    end
    payload
  end

  def serialize_tool(tool)
    {
      type: 'function',
      function: {
        name: tool.name,
        description: tool.description,
        parameters: tool.parameters
      }
    }
  end

  def parse_completion(data, trace)
    choice, message = extract_choice_message(data)
    usage = extract_completion_usage(data, trace)
    tool_calls = parse_tool_calls(message['tool_calls'])
    content = completion_text(message['content'])
    finish_reason = resolve_finish_reason(choice['finish_reason'], tool_calls)
    # A valid empty completion has usage to settle and may use the turn's
    # single correction. Missing messages and refusals are never replayed.
    if content.nil? && tool_calls.empty? && finish_reason == 'stop'
      raise Error, 'invalid_output' unless message.key?('content') && message['refusal'].blank?

      content = ''
    end

    Plugent::Assistant::ProviderContract::Response.new(
      content: content, tool_calls: tool_calls.freeze, finish_reason: finish_reason,
      usage: usage, provider: provider_name, model: model, model_version: data['model'], telemetry: trace
    )
  end

  def completion_text(content)
    return content if content.is_a?(String)
    return if content.nil?
    raise Error, 'invalid_output' unless content.is_a?(Array)

    # Never discard an unrecognized block and approve only the remaining text.
    content.map do |part|
      unless part.is_a?(Hash) && %w[text output_text].include?(part['type']) && part['text'].is_a?(String)
        raise Error, 'invalid_output'
      end

      part['text']
    end.join
  end

  def extract_choice_message(data)
    choice = data.is_a?(Hash) && data['choices'].is_a?(Array) ? data['choices'].first : nil
    message = choice.is_a?(Hash) ? choice['message'] : nil
    raise Error, 'invalid_output' unless message.is_a?(Hash)

    [choice, message]
  end

  def resolve_finish_reason(raw, tool_calls)
    raw.to_s.presence || (tool_calls.any? ? 'tool_calls' : 'stop')
  end

  def extract_completion_usage(data, trace)
    usage = data['usage'].is_a?(Hash) ? data['usage'] : {}
    completion = count(usage['completion_tokens'])
    reported = count(usage.dig('completion_tokens_details', 'reasoning_tokens')) || 0
    reasoning = [reported, completion].min if completion
    output_tokens = completion && (completion - reasoning)
    input_tokens = count(usage['prompt_tokens'])
    details = usage['prompt_tokens_details']
    cached = count(details['cached_tokens']) if details.is_a?(Hash)
    cached = nil unless input_tokens && cached && cached <= input_tokens
    trace.merge!(input_tokens: input_tokens, output_tokens: output_tokens, thinking_tokens: reasoning)
    { input_tokens: input_tokens, output_tokens: output_tokens, thinking_tokens: reasoning,
      cached_input_tokens: cached }
  end

  def parse_tool_calls(raw_calls)
    return [] if raw_calls.nil?
    raise Error, 'invalid_output' unless raw_calls.is_a?(Array)

    raw_calls.each_with_index.map { |entry, index| build_tool_call(entry, index) }
  end

  def build_tool_call(entry, index)
    raise Error, 'invalid_output' unless entry.is_a?(Hash) && entry['function'].is_a?(Hash)

    name = entry.dig('function', 'name')
    raise Error, 'invalid_output' unless name.is_a?(String) && name.present?

    raw_arguments = entry.dig('function', 'arguments')
    parsed, malformed = parse_tool_arguments(raw_arguments)
    call_id = entry['id'].is_a?(String) && entry['id'].present? ? entry['id'] : "call_#{index + 1}"
    Plugent::Assistant::ProviderContract::ToolCall.new(
      id: call_id, name: name, arguments: parsed, raw_arguments: raw_arguments, malformed: malformed
    )
  end

  def parse_tool_arguments(raw_arguments)
    return [raw_arguments, false] if raw_arguments.is_a?(Hash)
    return [nil, true] unless raw_arguments.is_a?(String)

    parsed = JSON.parse(raw_arguments, allow_duplicate_key: false)
    parsed.is_a?(Hash) ? [parsed, false] : [nil, true]
  rescue JSON::ParserError
    [nil, true]
  end
end
