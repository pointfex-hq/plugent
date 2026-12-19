# frozen_string_literal: true

class Plugent::Assistant::ProviderRouter
  Error = Plugent::Assistant::ProviderAdapter::Error
  VERSION = 3
  CIRCUIT = Plugent::Assistant::ProviderCircuit.new
  FAILOVER_STATUSES = [429, 503].freeze
  FAST_REJECTION_SECONDS = 1.0

  def self.configured
    new(providers: Plugent::Assistant::ProviderConfig.providers_from_env(primary_default: 'gemini', allow_generic_env: false))
  end

  def self.for_agent
    controlled = Plugent::Assistant::LlmRuntimeControlService.new.resolve_active_router
    return controlled if controlled

    providers = Plugent::Assistant::ProviderConfig.providers_from_env(allow_fallback: false)
    new(providers: providers, allow_fallback: false)
  end

  def initialize(providers:, circuit: CIRCUIT, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, allow_fallback: true)
    @allow_fallback = allow_fallback == true
    @providers = providers.select(&:configured?).first(@allow_fallback ? 2 : 1)
    @circuit = circuit
    @clock = clock
  end

  def replay_tool_contract?
    @providers.one? && @providers.first.replay_tool_contract?
  end

  def configured?
    @providers.any?
  end

  def supports_tools?
    @providers.any? { |provider| provider.respond_to?(:supports_tools?) && provider.supports_tools? }
  end

  def model
    @providers.first&.model
  end

  def reservation_microusd(input_tokens)
    estimates = @providers.filter_map do |provider|
      usd(provider.rates, input_tokens, provider.class::MAX_OUTPUT_TOKENS) if provider.rates
    end
    estimates.max || BigDecimal(0)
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

  def complete(request, &)
    raise Error, 'provider_unconfigured' unless configured?

    eligible = eligible_providers_for(request)
    raise Error, 'provider_capability_unsupported' if eligible.empty?

    started = @clock.call
    deadline = request.deadline || (started + (request.timeout_seconds || eligible.first.timeout_seconds))
    bounded_request = request.with(deadline: deadline)
    run_completion_attempts(eligible, bounded_request, started, &)
  end

  private

  def eligible_providers_for(request)
    return @providers unless request.tools.any?

    @providers.select { |provider| provider.respond_to?(:supports_tools?) && provider.supports_tools? }
  end

  def run_completion_attempts(eligible, request, started, &)
    attempts = []
    failure = 'provider_circuit_open'
    eligible.each do |provider|
      response, error, telemetry = attempt_completion_if_available(provider, request, &)
      next unless telemetry

      attempts << telemetry
      return response.with(telemetry: attempts.last.merge(attempts: attempts)) unless error

      failure = error.message
      break unless fast_rejection?(error, started)
    end

    raise Error.new(failure, attempts.last.to_h.merge(attempts: attempts)), cause: nil
  end

  def fast_rejection?(error, started)
    @allow_fallback && FAILOVER_STATUSES.include?(error.telemetry[:http_status]) && (@clock.call - started) <= FAST_REJECTION_SECONDS
  end

  def attempt_if_available(provider, **)
    key = [provider_label(provider), provider.model]
    permit = @circuit.admit(key, @clock.call)
    return unless permit

    result, error = attempt(provider, **)
    @circuit.record(key, permit: permit, healthy: result&.dig(:output).present?, now: @clock.call)
    [result, error, attempt_trace(provider, result, error)]
  end

  def attempt_completion_if_available(provider, request, &)
    key = [provider_label(provider), provider.model]
    permit = @circuit.admit(key, @clock.call)
    return unless permit

    response, error = attempt_completion(provider, request, &)
    healthy = response.present? && (response.final_text? || response.tool_calls?)
    @circuit.record(key, permit: permit, healthy: healthy, now: @clock.call)
    [response, error, completion_attempt_trace(provider, response, error)]
  rescue Plugent::Assistant::ReplyBudget::Rejected
    @circuit.cancel(key, permit: permit)
    raise
  end

  def attempt(provider, **)
    [provider.call(**), nil]
  rescue Error => e
    [nil, e]
  end

  def attempt_completion(provider, request, &)
    [provider.complete(request, &), nil]
  rescue Error => e
    [nil, e]
  end

  def success(provider, result, attempts)
    usage = result.values_at(:input, :output_tokens, :thinking)
    cost = usd(provider.rates, usage[0], usage[1] + usage[2]) / 1_000_000 if provider.rates && usage.all?
    result.merge(model: provider.model, cost_usd: cost, telemetry: attempts.last.merge(attempts: attempts))
  end

  def attempt_trace(provider, result, error)
    telemetry = error ? error.telemetry : result.fetch(:telemetry)
    telemetry.merge(provider: provider_label(provider), model: provider.model, failure: error&.message).compact
  end

  def completion_attempt_trace(provider, response, error)
    telemetry = error ? error.telemetry : response.telemetry
    telemetry.merge(provider: provider_label(provider), model: provider.model, failure: error&.message).compact
  end

  def provider_label(provider)
    provider.respond_to?(:provider_name) ? provider.provider_name : provider.class::NAME
  end

  def usd(rates, input_tokens, output_tokens)
    input_rate, output_rate = rates
    (input_rate * input_tokens) + (output_rate * output_tokens)
  end
end
