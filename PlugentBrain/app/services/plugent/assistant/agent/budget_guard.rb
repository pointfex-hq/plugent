# frozen_string_literal: true

class Plugent::Assistant::Agent::BudgetGuard
  def initialize(budget:, rate_limiter:)
    @budget = budget
    @rate_limiter = rate_limiter
  end

  def paused?
    @rate_limiter&.paused? == true
  end

  def reserve(context:, microusd:, trace:, meta: {})
    check_generation!(trace)
    check_rate_limit!(context.account_id, meta)
    micro_bdt = (microusd * Plugent::Assistant::ProviderPricing.usd_to_bdt_rate).ceil
    return reserve_durable(context, micro_bdt, trace, meta) if @budget.is_a?(Plugent::Assistant::ReplyBudget)

    error = @budget.reserve(context.account_id, micro_bdt)
    raise Plugent::Assistant::ReplyBudget::Rejected, error if error

    trace.record_budget_reservation(micro_bdt)
    nil
  end

  def generation_matches?(trace)
    return true unless trace.respond_to?(:expected_generation) && trace.expected_generation.present?

    Plugent::Assistant::LlmControlStore.new.generation_matches?(trace.expected_generation)
  end

  def check_generation!(trace)
    return if generation_matches?(trace)

    raise Plugent::Assistant::ReplyBudget::Rejected, 'stale_generation'
  end

  def settle(account_id:, reservation:, usage:, telemetry:)
    return unless reservation && @budget.is_a?(Plugent::Assistant::ReplyBudget)

    @budget.settle_attempt(account_id: account_id, attempt_id: reservation.attempt_id, usage: usage, telemetry: telemetry || {})
  end

  def record_cooldown(meta:, telemetry:)
    return unless @rate_limiter && meta.is_a?(Hash) && meta[:credential_alias].present?
    return unless [429, 503].include?(telemetry&.dig(:http_status))

    @rate_limiter.record_cooldown(credential_alias: meta[:credential_alias], retry_after_seconds: telemetry[:retry_after_seconds])
  end

  private

  def check_rate_limit!(account_id, meta)
    return unless @rate_limiter && meta.is_a?(Hash) && meta[:credential_alias].present?

    estimated_tokens = (meta[:wire_bytes].to_i / 4) + 512
    @rate_limiter.admit!(account_id: account_id, credential_alias: meta[:credential_alias], estimated_tokens: estimated_tokens)
  end

  def reserve_durable(context, micro_bdt, trace, meta)
    merged_meta = (meta || {}).merge(claim_token: trace.claim_token)
    reservation = @budget.reserve_attempt(
      account_id: context.account_id, micro_bdt: micro_bdt, turn_id: trace.turn_id, attempt_no: trace.attempt_number, meta: merged_meta
    )
    authorize_dispatch!(context, reservation, trace)
    trace.record_budget_reservation(micro_bdt)
    reservation
  end

  def authorize_dispatch!(context, reservation, trace)
    authorized = check_mark_dispatching(context, reservation, trace)
    return if authorized

    @budget.cancel_before_dispatch(account_id: context.account_id, attempt_id: reservation.attempt_id)
    raise Plugent::Assistant::ReplyBudget::Rejected, 'attempt_fenced'
  end

  def check_mark_dispatching(context, reservation, trace)
    @budget.mark_dispatching(
      account_id: context.account_id, attempt_id: reservation.attempt_id, claim_token: trace.claim_token,
      expected_generation: trace.expected_generation, session_lock_key: trace.session_lock_key
    ) { !paused? && trace.current_claim? }
  rescue StandardError
    false
  end
end
