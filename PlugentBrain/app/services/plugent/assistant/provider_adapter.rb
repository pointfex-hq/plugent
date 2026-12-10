# frozen_string_literal: true

require 'net/http'
require 'timeout'

class Plugent::Assistant::ProviderAdapter
  include Plugent::Assistant::ProviderPrompts

  DEADLINE_SECONDS = 5
  DeadlineExceeded = Class.new(StandardError)
  Error = Class.new(StandardError) do
    attr_reader :telemetry

    def initialize(reason, telemetry = {})
      super(reason)
      @telemetry = telemetry
    end
  end

  attr_reader :model

  def initialize(key:, model:, logger: Rails.logger)
    @key = key
    @model = self.class::RATES.key?(model) ? model : nil
    @logger = logger
  end

  def configured?
    model.present? && @key.present?
  end

  def rates
    self.class::RATES.fetch(model)
  end

  def call(facts:, language:, mode: :wording, deadline: nil)
    raise Error, 'provider_unconfigured' unless configured?

    started = monotonic
    trace = { provider: self.class::NAME, model: model, thinking_level: self.class::THINKING_LEVEL }
    generate(facts, language, mode, deadline || (started + DEADLINE_SECONDS), trace)
  ensure
    if trace
      trace[:total_ms] = elapsed(started)
      @logger.info(JSON.generate(event: "plugent_#{self.class::NAME}_call", **trace))
    end
  end

  private

  def generate(facts, language, mode, deadline, trace)
    remaining = deadline - monotonic
    raise DeadlineExceeded unless remaining.positive?

    Timeout.timeout(remaining, DeadlineExceeded) do
      request = build_request(facts, language, mode)
      validate_output(parse(exchange(request, remaining, trace), trace, mode), trace)
    end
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
    http = Net::HTTP.new(self.class::HOST, 443, nil)
    http.use_ssl = true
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
end
