# frozen_string_literal: true

require 'net/http'
require 'timeout'
require 'uri'

class Plugent::Assistant::ProviderAdapter
  include Plugent::Assistant::OfflineToolReplay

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

  attr_reader :model, :timeout_seconds, :max_output_tokens, :profile_key, :profile_fingerprint, :profile_rates, :credential_alias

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
    assign_profile_options(options)
  end

  def configured?
    model.present? && @endpoint_uri.present? && (!@require_key || @key.present?)
  end

  def supports_tools?
    @supports_tools
  end

  def allow_generic_rates?
    @allow_generic_rates
  end

  def provider_name
    self.class::NAME
  end

  def rates
    @profile_rates || self.class::RATES[model]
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

  def assign_profile_options(options)
    @profile_rates = options[:profile_rates]
    @profile_key = options[:profile_key]
    @profile_fingerprint = options[:profile_fingerprint]
    @credential_alias = options[:credential_alias].presence || "PLUGENT_#{provider_name.upcase}_API_KEY"
  end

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

  def execute_completion(request, deadline, trace, &)
    with_deadline(deadline, trace) do |remaining|
      http_request = build_completion_request(request)
      Plugent::Assistant::ProviderErrorClassifier.record_request_size(http_request, trace, framing: PROMPT_FRAMING_TOKENS)
      trace[:stage] = 'budget_reserve'
      reserve_for_completion(http_request, request, trace, &)
      parse_completion(exchange(http_request, remaining, trace), trace)
    end
  end

  def reserve_for_completion(http_request, request, trace)
    return unless block_given?

    guard = yield(Plugent::Assistant::ProviderPricing.reservation_microusd(self, http_request, request), attempt_meta(http_request))
    return unless guard.respond_to?(:call) && !guard.call

    raise Error.new('attempt_fenced', trace.merge(stage: 'budget_reserve', failure_class: 'unknown'))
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

  # Cached prompt tokens are a subset of input tokens. A missing or inconsistent count stays unknown
  # (nil) rather than zero, so it can never lower a charge or overstate cache use.
  def cached_count(value, input_tokens)
    cached = count(value)
    cached if cached && (input_tokens.nil? || cached <= input_tokens)
  end

  def attempt_meta(http_request)
    { provider: provider_name, model: model, rates: Plugent::Assistant::ProviderPricing.resolve_rates(self),
      profile_key: profile_key, profile_fingerprint: profile_fingerprint,
      credential_alias: credential_alias, wire_bytes: http_request.body.bytesize }
  end
end
