# frozen_string_literal: true

class Plugent::Assistant::Gemini < Plugent::Assistant::ProviderAdapter
  NAME = 'gemini'
  HOST = 'generativelanguage.googleapis.com'
  RATES = { 'gemini-3.1-flash-lite' => [BigDecimal('0.25'), BigDecimal('1.50')] }.freeze
  VERSION = 2
  THINKING_LEVEL = 'MINIMAL'
  MAX_OUTPUT_TOKENS = 256

  def initialize(key: ENV.fetch('GEMINI_API_KEY', nil), model: ENV.fetch('PLUGENT_GEMINI_MODEL', nil), logger: Rails.logger)
    super
  end

  private

  def build_request(facts, language, mode)
    request = Net::HTTP::Post.new("/v1beta/models/#{model}:generateContent")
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
end
