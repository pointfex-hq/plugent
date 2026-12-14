# frozen_string_literal: true

require 'net/http'
require 'timeout'
require 'uri'

class Plugent::Assistant::ProviderAdapter
  include Plugent::Assistant::ProviderPrompts

  DEADLINE_SECONDS = 5
  DEFAULT_BASE_URL = nil
  PROMPT_FRAMING_TOKENS = 512
  DeadlineExceeded = Class.new(StandardError)
  Error = Class.new(StandardError) do
    attr_reader :telemetry

    def initialize(reason, telemetry = {})
      super(reason)
      @telemetry = telemetry
    end
  end

  attr_reader :model, :timeout_seconds, :max_output_tokens

  def initialize(key:, model:, logger: Rails.logger, **options)
    @key = key.to_s.strip.presence
    @model = model.to_s.strip.presence
    @logger = logger
    @endpoint_uri = parse_base_url(options[:base_url] || default_base_url)
    @timeout_seconds = options[:timeout_seconds] || DEADLINE_SECONDS
    @max_output_tokens = options[:max_output_tokens] || self.class::MAX_OUTPUT_TOKENS
    @supports_tools = options.fetch(:supports_tools, true) == true
    @require_key = options.fetch(:require_key, true)
    @allow_generic_rates = options.fetch(:allow_generic_rates, false)
  end

  def configured?
    model.present? && @endpoint_uri.present? && (!@require_key || @key.present?)
  end

  def supports_tools?
    @supports_tools
  end

  def provider_name
    self.class::NAME
  end

  def rates
    self.class::RATES[model]
  end

  def call(facts:, language:, mode: :wording, deadline: nil)
    raise Error, 'provider_unconfigured' unless configured?

    started = monotonic
    trace = { provider: provider_name, model: model, thinking_level: self.class::THINKING_LEVEL }
    generate(facts, language, mode, deadline || (started + DEADLINE_SECONDS), trace)
  ensure
    log_trace("plugent_#{provider_name}_call", started, trace) if trace
  end

  def complete(request, &)
    raise Error, 'provider_unconfigured' unless configured?
    raise Error, 'provider_capability_unsupported' if request.tools.any? && !supports_tools?

    started = monotonic
    trace = { provider: provider_name, model: model, tool_schema_count: request.tools.size }
    request_deadline = request.deadline || (started + (request.timeout_seconds || timeout_seconds))
    deadline = [request_deadline, started + timeout_seconds].min
    execute_completion(request, deadline, trace, &)
  ensure
    log_trace("plugent_#{provider_name}_complete", started, trace) if trace
  end

  def inspect
    "#<#{self.class.name} provider=#{provider_name.inspect} model=#{model.inspect} " \
      "configured=#{configured?} supports_tools=#{supports_tools?}>"
  end

  private

  def default_base_url
    return self.class::DEFAULT_BASE_URL if self.class::DEFAULT_BASE_URL.present?
    return "https://#{self.class::HOST}" if defined?(self.class::HOST) && self.class::HOST.present?

    nil
  end

  def parse_base_url(raw)
    return if raw.blank?

    uri = URI.parse(raw.to_s.strip)
    return unless %w[http https].include?(uri.scheme) && uri.host.present?

    uri
  rescue URI::InvalidURIError
    nil
  end

  def base_path
    @endpoint_uri.path.to_s.delete_suffix('/')
  end

  def generate(facts, language, mode, deadline, trace)
    with_deadline(deadline, trace) do |remaining|
      request = build_request(facts, language, mode)
      Plugent::Assistant::ProviderErrorClassifier.record_request_size(request, trace)
      validate_output(parse(exchange(request, remaining, trace), trace, mode), trace)
    end
  end

  def execute_completion(request, deadline, trace)
    with_deadline(deadline, trace) do |remaining|
      http_request = build_completion_request(request)
      Plugent::Assistant::ProviderErrorClassifier.record_request_size(http_request, trace, framing: PROMPT_FRAMING_TOKENS)
      trace[:stage] = 'budget_reserve'
      yield completion_reservation_microusd(http_request, request) if block_given?
      parse_completion(exchange(http_request, remaining, trace), trace)
    end
  end

  def with_deadline(deadline, trace)
    trace[:stage] = 'request_build'
    remaining = deadline - monotonic
    raise DeadlineExceeded unless remaining.positive?

    Timeout.timeout(remaining, DeadlineExceeded) { yield remaining }
  rescue DeadlineExceeded, Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout => e
    fail_call('provider_timeout', e, trace)
  rescue SystemCallError, SocketError, IOError, OpenSSL::SSL::SSLError => e
    fail_call('provider_unavailable', e, trace)
  rescue JSON::ParserError, TypeError, NoMethodError, KeyError => e
    fail_call('invalid_output', e, trace)
  rescue Error => e
    fail_call(e.message, e, trace)
  end

  def validate_output(result, trace)
    output = result[:output]
    result[:output] = nil unless output.is_a?(String) && JSON.parse(output).is_a?(Hash)
    trace[:error_class] = 'InvalidOutput' unless result[:output]
    result.merge(telemetry: trace)
  end

  def exchange(request, remaining, trace)
    trace[:stage] = 'http_exchange'
    started = monotonic
    data = nil
    connection(remaining).request(request) do |response|
      trace[:ttfb_ms] = elapsed(started)
      trace[:http_status] = response.code.to_i
      Plugent::Assistant::ProviderErrorClassifier.read_rate_headers(response, trace)
      raise Error, Plugent::Assistant::ProviderErrorClassifier.record_http_error(response, trace) unless response.is_a?(Net::HTTPSuccess)

      trace[:stage] = 'response_parse'
      data = JSON.parse(response.body)
    end
    data
  end

  def connection(remaining)
    http = Net::HTTP.new(@endpoint_uri.host, @endpoint_uri.port, nil)
    http.use_ssl = (@endpoint_uri.scheme == 'https')
    http.open_timeout = http.write_timeout = [3, remaining].min
    http.read_timeout = remaining
    http.max_retries = 0
    http
  end

  def log_trace(event, started, trace)
    trace[:total_ms] = elapsed(started)
    @logger.info(JSON.generate(event: event, **trace))
  end

  def monotonic
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  def elapsed(started)
    ((monotonic - started) * 1000).round
  end

  def fail_call(reason, error, trace)
    trace[:error_class] = error.class.name
    trace[:failure_class] ||= Plugent::Assistant::ProviderErrorClassifier.classify(reason: reason, http_status: trace[:http_status])
    raise Error.new(reason, trace), cause: nil
  end

  def count(value)
    value if value.is_a?(Integer) && value >= 0
  end

  def completion_reservation_microusd(http_request, request)
    input_rate, output_rate = completion_rates
    # Reserve one token per wire byte plus template framing. This includes tool
    # schemas, arguments and results and avoids a tokenizer-specific bytes/token ratio.
    input_tokens = http_request.body.bytesize + PROMPT_FRAMING_TOKENS
    (input_rate * input_tokens) + (output_rate * (request.max_output_tokens || max_output_tokens))
  end

  def completion_rates
    configured_rates("PLUGENT_#{provider_name.upcase}") ||
      (@allow_generic_rates && configured_rates('PLUGENT_LLM')) || rates ||
      raise(Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured')
  end

  def configured_rates(prefix)
    raw = ENV.values_at("#{prefix}_INPUT_RATE_USD_PER_M", "#{prefix}_OUTPUT_RATE_USD_PER_M").map(&:presence)
    return if raw.none?
    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured' unless ENV["#{prefix}_RATES_MODEL"] == model

    raw.map { |rate| parse_rate(rate) }
  end

  def parse_rate(raw)
    rate = BigDecimal(raw.to_s, exception: false)
    return rate if rate&.finite? && rate >= 0

    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured'
  end
end
