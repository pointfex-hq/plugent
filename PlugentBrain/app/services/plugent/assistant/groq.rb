# frozen_string_literal: true

class Plugent::Assistant::Groq < Plugent::Assistant::OpenaiCompatible
  NAME = 'groq'
  HOST = 'api.groq.com'
  DEFAULT_BASE_URL = 'https://api.groq.com/openai/v1'
  RATES = {
    'openai/gpt-oss-20b' => [BigDecimal('0.17'), BigDecimal('0.36')],
    'llama-3.3-70b-versatile' => [BigDecimal('0.59'), BigDecimal('0.79')],
    'llama-3.1-8b-instant' => [BigDecimal('0.05'), BigDecimal('0.08')]
  }.freeze
  THINKING_LEVEL = 'low'
  MAX_OUTPUT_TOKENS = 512

  def initialize(key: ENV.fetch('GROQ_API_KEY', nil), model: ENV.fetch('PLUGENT_GROQ_MODEL', nil),
                 base_url: ENV.fetch('PLUGENT_GROQ_BASE_URL', DEFAULT_BASE_URL),
                 logger: Rails.logger, **options)
    super(key: key, model: model, base_url: base_url, logger: logger,
          require_key: options.fetch(:require_key, true), **options.except(:require_key))
  end

  private

  def completion_payload_extras(request)
    extras = { max_completion_tokens: request.max_output_tokens || max_output_tokens }
    if %r{\Aopenai/gpt-oss-(20b|120b)\z}.match?(model)
      extras[:reasoning_effort] = THINKING_LEVEL
      extras[:reasoning_format] = 'hidden'
    end
    extras
  end

  def build_request(facts, language, mode)
    request = Net::HTTP::Post.new("#{base_path}/chat/completions")
    request['Authorization'] = "Bearer #{@key}"
    request['Content-Type'] = 'application/json'
    request.body = JSON.generate(payload(facts, language, mode))
    request
  end

  def payload(facts, language, mode)
    {
      model: model, max_completion_tokens: mode == :drafts ? 1500 : MAX_OUTPUT_TOKENS,
      reasoning_effort: THINKING_LEVEL, temperature: 0,
      messages: [{ role: 'system', content: instruction(mode) },
                 { role: 'user', content: JSON.generate(language: language, facts: facts) }],
      response_format: { type: 'json_schema', json_schema: { name: mode.to_s, strict: true, schema: response_schema(facts, mode) } }
    }
  end

  def instruction(mode)
    prompt = PROMPTS.fetch(mode)
    mode == :interpret ? "#{prompt} Set topic to none when the intent is not FAQ." : prompt
  end

  def response_schema(facts, mode)
    schema = strict_schema(schema_for(mode))
    properties = schema.fetch(:properties)
    case mode
    when :interpret then properties.fetch('topic')[:enum] += ['none']
    when :tailored
      ids = facts.fetch(:facts).keys
      slots = ids.map { |id| "{{#{id}}}" }
      framed = facts.fetch(:allowed_frames).product(slots).map { |pair| pair.join(' ') }
      properties.fetch('clauses').fetch(:items)[:enum] = slots + framed + facts.fetch(:general_advice)
      properties.fetch('sources').fetch(:items)[:enum] = ids
    end
    schema
  end

  def strict_schema(schema)
    result = schema.merge(type: schema.fetch(:type).downcase)
    if result[:properties]
      result[:properties] = result.fetch(:properties).transform_values { |value| strict_schema(value) }
      result[:required] = result.fetch(:properties).keys
      result[:additionalProperties] = false
    elsif result[:items]
      result[:items] = strict_schema(result.fetch(:items))
    end
    result
  end

  def parse(data, trace, mode)
    choice = Array(data['choices']).first || {}
    usage = data['usage'].is_a?(Hash) ? data['usage'] : {}
    completion = count(usage['completion_tokens'])
    reported = count(usage.dig('completion_tokens_details', 'reasoning_tokens')) || 0
    reasoning = [reported, completion].min if completion
    trace.merge!(input_tokens: count(usage['prompt_tokens']), thinking_tokens: reasoning,
                 output_tokens: completion && (completion - reasoning))
    output = structured_content(choice, mode) if choice['finish_reason'] == 'stop'
    { output: output, version: data['model'], input: trace[:input_tokens],
      output_tokens: trace[:output_tokens], thinking: trace[:thinking_tokens] }
  end

  def structured_content(choice, mode)
    output = choice.dig('message', 'content')
    return output unless mode == :interpret && output.is_a?(String)

    proposal = JSON.parse(output)
    if proposal.is_a?(Hash) && proposal['intent'] != 'faq' && proposal['topic'] == 'none'
      proposal.delete('topic')
      return JSON.generate(proposal)
    end

    output
  end
end
