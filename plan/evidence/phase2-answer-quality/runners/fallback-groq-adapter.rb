# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage' &&
                                                          ENV['REDIS_URL'] == 'redis://plugent-t1-redis:6379/14'
abort 'Clear other provider credentials' if ENV['GEMINI_API_KEY'].present? || ENV['OPENAI_API_KEY'].present?

class FictionalGroq < Plugent::Assistant::Gemini
  MODEL = 'openai/gpt-oss-20b'
  INPUT_RATE = BigDecimal('0.17')
  OUTPUT_RATE = BigDecimal('0.36')
  MAX_REQUESTS = 8
  attr_reader :requests
  attr_accessor :fixture_failure

  def initialize
    @key = ENV.fetch('GROQ_API_KEY')
    @model = MODEL
    @requests = []
  end

  def call(facts:, language:, mode: :wording)
    raise Error, 'provider_timeout' if fixture_failure
    raise Error, 'provider_quota' if requests.size >= MAX_REQUESTS

    trace = { mode: mode, model: model }
    requests << trace
    started = monotonic
    response = request(facts, language, mode)
    trace[:http_status] = response.code.to_i
    trace[:remaining_requests] = response['x-ratelimit-remaining-requests']&.to_i
    trace[:remaining_tokens] = response['x-ratelimit-remaining-tokens']&.to_i
    raise Error.new('provider_quota', trace) if response.code == '429'
    raise Error.new('provider_unavailable', trace) unless response.is_a?(Net::HTTPSuccess)

    data = JSON.parse(response.body)
    choice = data.fetch('choices').first
    usage = data.fetch('usage', {})
    trace[:input_tokens] = usage['prompt_tokens']
    trace[:output_tokens] = usage['completion_tokens']
    trace[:finish_reason] = choice.fetch('finish_reason')
    output = choice.dig('message', 'content') if trace[:finish_reason] == 'stop'
    { output: output, input: trace[:input_tokens], output_tokens: trace[:output_tokens], thinking: 0, telemetry: trace }
  rescue Timeout::Error, Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout
    raise Error.new('provider_timeout', trace), cause: nil
  rescue SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError
    raise Error.new('provider_unavailable', trace), cause: nil
  rescue JSON::ParserError, KeyError, TypeError, NoMethodError
    raise Error.new('invalid_output', trace), cause: nil
  ensure
    trace[:total_ms] = elapsed(started) if started
  end

  private

  def request(facts, language, mode)
    req = Net::HTTP::Post.new('/openai/v1/chat/completions')
    req['Authorization'] = "Bearer #{@key}"
    req['Content-Type'] = 'application/json'
    req.body = JSON.generate(payload_for_groq(facts, language, mode))
    http = Net::HTTP.new('api.groq.com', 443, nil)
    http.use_ssl = true
    http.open_timeout = 3
    http.read_timeout = http.write_timeout = DEADLINE_SECONDS
    http.max_retries = 0
    Timeout.timeout(DEADLINE_SECONDS) { http.request(req) }
  end

  def payload_for_groq(facts, language, mode)
    schema = strict_schema(schema_for(mode))
    if mode == :tailored
      ids = facts.fetch(:facts).keys
      slots = ids.map { |id| "{{#{id}}}" }
      clauses = slots + facts.fetch(:allowed_frames).product(slots).map { |pair| pair.join(' ') }
      schema[:properties]['clauses'][:items][:enum] = clauses + facts.fetch(:general_advice)
      schema[:properties]['sources'][:items][:enum] = ids
    end
    { model: model, reasoning_effort: 'low', max_completion_tokens: mode == :drafts ? 1500 : 512, temperature: 0,
      messages: [{ role: 'system', content: PROMPTS.fetch(mode) }, { role: 'user', content: JSON.generate(language: language, facts: facts) }],
      response_format: { type: 'json_schema', json_schema: { name: mode.to_s, strict: true, schema: schema } } }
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
end

# The injection only exists in this one Rails runner. The app's normal provider remains Gemini.
module FictionalPreviewProvider
  def initialize(provider: PROVIDER, **options)
    super(provider: provider, **options)
  end
end

module FictionalGroundedMetrics
  def call(...)
    super.tap { |result| Thread.current[:fictional_reply_metrics] = result.fetch(:metrics) }
  end

  private

  def cost(input, output)
    return super unless @provider.is_a?(FictionalGroq)

    (FictionalGroq::INPUT_RATE * input + FictionalGroq::OUTPUT_RATE * output) * Plugent::Assistant::GroundedReply::USD_BDT
  end
end

PROVIDER = FictionalGroq.new
Plugent::KnowledgeDrafts.prepend(FictionalPreviewProvider)
Plugent::Assistant::GroundedReply.prepend(FictionalPreviewProvider, FictionalGroundedMetrics)
Plugent::PreviewTurnJob.queue_adapter = :inline
