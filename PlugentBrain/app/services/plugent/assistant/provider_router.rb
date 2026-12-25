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

  def attempt_completion(provider, request, &)
    [provider.complete(request, &), nil]
  rescue Error => e
    [nil, e]
  end

  def completion_attempt_trace(provider, response, error)
    telemetry = error ? error.telemetry : response.telemetry
    telemetry.merge(provider: provider_label(provider), model: provider.model, failure: error&.message).compact
  end

  def provider_label(provider)
    provider.respond_to?(:provider_name) ? provider.provider_name : provider.class::NAME
  end
end
