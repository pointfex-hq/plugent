# frozen_string_literal: true

class Plugent::Assistant::ProviderRouter
  Error = Plugent::Assistant::ProviderAdapter::Error
  VERSION = 3
  CIRCUIT = Plugent::Assistant::ProviderCircuit.new
  FAILOVER_STATUSES = [429, 503].freeze
  FAST_REJECTION_SECONDS = 1.0

  def self.configured
    providers = { 'gemini' => Plugent::Assistant::Gemini, 'groq' => Plugent::Assistant::Groq }
    names = [ENV.fetch('PLUGENT_PRIMARY_PROVIDER', 'gemini'), ENV.fetch('PLUGENT_FALLBACK_PROVIDER', nil)].compact.uniq
    new(providers: names.filter_map { |name| providers[name]&.new })
  end

  def initialize(providers:, circuit: CIRCUIT, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @providers = providers.select(&:configured?).first(2)
    @circuit = circuit
    @clock = clock
  end

  def configured?
    @providers.any?
  end

  def model
    @providers.first&.model
  end

  def reservation_microusd(input_tokens)
    @providers.map { |provider| usd(provider.rates, input_tokens, provider.class::MAX_OUTPUT_TOKENS) }.max
  end

  def call(facts:, language:, mode: :wording)
    raise Error, 'provider_unconfigured' unless configured?

    started = @clock.call
    deadline = started + Plugent::Assistant::ProviderAdapter::DEADLINE_SECONDS
    attempts = []
    failure = 'provider_circuit_open'
    @providers.each do |provider|
      result, error, telemetry = attempt_if_available(provider, facts: facts, language: language, mode: mode, deadline: deadline)
      next unless telemetry

      attempts << telemetry
      return success(provider, result, attempts) unless error

      failure = error.message
      break unless fast_rejection?(error, started)
    end

    raise Error.new(failure, attempts.last.to_h.merge(attempts: attempts)), cause: nil
  end

  private

  def fast_rejection?(error, started)
    FAILOVER_STATUSES.include?(error.telemetry[:http_status]) && (@clock.call - started) <= FAST_REJECTION_SECONDS
  end

  def attempt_if_available(provider, **)
    key = [provider.class::NAME, provider.model]
    permit = @circuit.admit(key, @clock.call)
    return unless permit

    result, error = attempt(provider, **)
    @circuit.record(key, permit: permit, healthy: result&.dig(:output).present?, now: @clock.call)
    [result, error, attempt_trace(provider, result, error)]
  end

  def attempt(provider, **)
    [provider.call(**), nil]
  rescue Error => e
    [nil, e]
  end

  def success(provider, result, attempts)
    usage = result.values_at(:input, :output_tokens, :thinking)
    cost = usd(provider.rates, usage[0], usage[1] + usage[2]) / 1_000_000 if usage.all?
    result.merge(model: provider.model, cost_usd: cost, telemetry: attempts.last.merge(attempts: attempts))
  end

  def attempt_trace(provider, result, error)
    telemetry = error ? error.telemetry : result.fetch(:telemetry)
    telemetry.merge(provider: provider.class::NAME, model: provider.model, failure: error&.message).compact
  end

  def usd(rates, input_tokens, output_tokens)
    input_rate, output_rate = rates
    (input_rate * input_tokens) + (output_rate * output_tokens)
  end
end
