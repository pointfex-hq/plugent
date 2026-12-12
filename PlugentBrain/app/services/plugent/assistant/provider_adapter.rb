# frozen_string_literal: true

require 'net/http'
require 'timeout'
require 'uri'

class Plugent::Assistant::ProviderAdapter
  include Plugent::Assistant::ProviderPrompts

  DEADLINE_SECONDS = 5
  DEFAULT_BASE_URL = nil
  DEFAULT_FALLBACK_RATES = [BigDecimal('1.00'), BigDecimal('3.00')].freeze
  LOCAL_HOSTS = %w[localhost 127.0.0.1 ::1 host.docker.internal].freeze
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

  def reservation_microusd(input_tokens)
    input_rate, output_rate = effective_rates
    (input_rate * input_tokens) + (output_rate * max_output_tokens)
  end

  def call(facts:, language:, mode: :wording, deadline: nil)
    raise Error, 'provider_unconfigured' unless configured?

    started = monotonic
    trace = { provider: provider_name, model: model, thinking_level: self.class::THINKING_LEVEL }
    generate(facts, language, mode, deadline || (started + DEADLINE_SECONDS), trace)
  ensure
    log_trace("plugent_#{provider_name}_call", started, trace) if trace
  end

  def complete(request)
    raise Error, 'provider_unconfigured' unless configured?
    raise Error, 'provider_capability_unsupported' if request.tools.any? && !supports_tools?

    started = monotonic
    trace = { provider: provider_name, model: model, tool_schema_count: request.tools.size }
    deadline = request.deadline || (started + (request.timeout_seconds || timeout_seconds))
    execute_completion(request, deadline, trace)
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
      validate_output(parse(exchange(request, remaining, trace), trace, mode), trace)
    end
  end

  def execute_completion(request, deadline, trace)
    with_deadline(deadline, trace) do |remaining|
      http_request = build_completion_request(request)
      data = exchange(http_request, remaining, trace)
      parse_completion(data, trace)
    end
  end

  def with_deadline(deadline, trace)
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
    started = monotonic
    data = nil
    connection(remaining).request(request) do |response|
      trace[:ttfb_ms] = elapsed(started)
      trace[:http_status] = response.code.to_i
      read_rate_headers(response, trace)
      raise Error, 'provider_quota' if trace[:http_status] == 429
      raise Error, 'provider_unavailable' unless response.is_a?(Net::HTTPSuccess)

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

  def read_rate_headers(response, trace)
    %w[retry-after x-ratelimit-limit-requests x-ratelimit-limit-tokens].each do |header|
      value = response[header]
      trace[header.tr('-', '_').to_sym] = value.to_i if value&.match?(/\A\d{1,10}\z/)
    end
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
    raise Error.new(reason, trace), cause: nil
  end

  def count(value)
    value if value.is_a?(Integer) && value >= 0
  end

  def effective_rates
    configured_env_rates || rates || unlisted_rates
  end

  def configured_env_rates
    raw_in = ENV['PLUGENT_LLM_INPUT_RATE_USD_PER_M'].presence
    raw_out = ENV['PLUGENT_LLM_OUTPUT_RATE_USD_PER_M'].presence
    return unless raw_in && raw_out

    pair = [BigDecimal(raw_in), BigDecimal(raw_out)]
    pair if pair.all? { |rate| rate >= 0 }
  rescue ArgumentError
    nil
  end

  def unlisted_rates
    return [BigDecimal(0), BigDecimal(0)] if !@require_key && LOCAL_HOSTS.include?(@endpoint_uri&.host&.downcase)

    DEFAULT_FALLBACK_RATES
  end
end
