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
end
