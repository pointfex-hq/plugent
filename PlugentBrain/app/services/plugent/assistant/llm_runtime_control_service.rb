# frozen_string_literal: true

class Plugent::Assistant::LlmRuntimeControlService
  class Error < StandardError; end
  class StaleEditError < Error; end
  class ProfileRejectedError < Error; end

  DEFAULT_DRAIN_TIMEOUT = 10.0
  DRAIN_POLL_INTERVAL = 0.05

  def initialize(store: Plugent::Assistant::LlmControlStore.new,
                 registry: Plugent::Assistant::LlmProfileRegistry.new,
                 clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @store = store
    @registry = registry
    @clock = clock
  end

  def state
    @store.current(role: 'super_admin')
  end

  def verify_profile!(profile_key:, actor_id:, replay_runner: nil, &block)
    profile = fetch_eligible_profile!(profile_key)
    run_compatibility_replay!(profile, replay_runner || block)
    @store.with_control_tx do
      control = @store.locked_current
      verified = control.verified_fingerprints.merge(
        profile.key => { 'fingerprint' => profile.fingerprint, 'verified_at' => Time.current.iso8601 }
      )
      control.update!(verified_fingerprints: verified, updated_by_id: actor_id)
      @store.record_audit!(actor_id: actor_id, action: 'verify', from_profile_key: control.active_profile_key,
                           to_profile_key: profile.key, profile_fingerprint: profile.fingerprint,
                           generation: control.generation, outcome: 'ok')
      control
    end
  end

  def activate!(profile_key:, actor_id:, expected_lock_version:, drain_timeout: DEFAULT_DRAIN_TIMEOUT, &active_turns)
    profile = fetch_eligible_profile!(profile_key)
    ensure_verified!(profile)
    generation = begin_drain!(actor_id: actor_id, expected_lock_version: expected_lock_version)
    drained = wait_for_drain(drain_timeout, &active_turns)
    finalize_switch!(generation: generation, profile: profile, actor_id: actor_id, action: 'activate', drained: drained)
  end

  def restore_previous!(actor_id:, expected_lock_version:, drain_timeout: DEFAULT_DRAIN_TIMEOUT, &active_turns)
    current = state
    prev_key = current.previous_profile_key
    raise ProfileRejectedError, 'no_previous_profile' if prev_key.blank?

    profile = fetch_eligible_profile!(prev_key)
    ensure_restorable!(current, profile)
    generation = begin_drain!(actor_id: actor_id, expected_lock_version: expected_lock_version)
    drained = wait_for_drain(drain_timeout, &active_turns)
    finalize_switch!(generation: generation, profile: profile, actor_id: actor_id, action: 'restore', drained: drained)
  end

  def pause!(actor_id:, expected_lock_version:)
    toggle_pause!(paused: true, action: 'pause', actor_id: actor_id, expected_lock_version: expected_lock_version)
  end

  def resume!(actor_id:, expected_lock_version:)
    toggle_pause!(paused: false, action: 'resume', actor_id: actor_id, expected_lock_version: expected_lock_version)
  end

  def resolve_active_router(data_class: 'fictional_only')
    control = @store.current(role: 'assistant')
    return unavailable_router if control.active_profile_key.blank? && ENV['PLUGENT_LLM_PROFILES_JSON'].present?
    return if control.active_profile_key.blank?

    profile = @registry.fetch(control.active_profile_key)
    return unavailable_router unless profile && profile.fingerprint == control.active_profile_fingerprint

    @registry.build_router(profile, require_tools: true, data_class: data_class)
  rescue Plugent::Assistant::LlmProfile::EligibilityError, ActiveRecord::ActiveRecordError, PG::Error
    unavailable_router
  end

  private

  def unavailable_router
    Plugent::Assistant::ProviderRouter.new(providers: [], allow_fallback: false)
  end

  def fetch_eligible_profile!(profile_key)
    profile = @registry.fetch(profile_key)
    raise ProfileRejectedError, 'profile_not_found' unless profile

    profile.validate_eligibility!(require_tools: true, data_class: 'fictional_only')
    profile
  rescue Plugent::Assistant::LlmProfile::EligibilityError => e
    raise ProfileRejectedError, e.message
  end

  def ensure_verified!(profile)
    recorded = state.verified_fingerprints.dig(profile.key, 'fingerprint')
    raise ProfileRejectedError, 'profile_unverified' unless recorded == profile.fingerprint
  end

  def ensure_restorable!(control, profile)
    matches_previous = control.previous_profile_fingerprint == profile.fingerprint
    matches_verified = control.verified_fingerprints.dig(profile.key, 'fingerprint') == profile.fingerprint
    raise ProfileRejectedError, 'profile_unverified' unless matches_previous || matches_verified
  end

  def run_compatibility_replay!(profile, replay_runner)
    router = @registry.build_router(profile, require_tools: true, data_class: 'fictional_only',
                                             circuit: Plugent::Assistant::ProviderCircuit.new)
    raise ProfileRejectedError, 'compatibility_replay_failed' unless router.configured? && router.supports_tools?
    raise ProfileRejectedError, 'compatibility_replay_required' unless replay_runner

    passed = replay_runner.call(profile, router)
    raise ProfileRejectedError, 'compatibility_replay_failed' unless passed == true
  end

  def begin_drain!(actor_id:, expected_lock_version:)
    @store.with_control_tx do
      control = @store.locked_current
      raise StaleEditError, 'stale_lock_version' unless control.lock_version == expected_lock_version.to_i

      raise StaleEditError, 'already_draining' if control.draining?

      control.update!(draining: true, generation: control.generation + 1, updated_by_id: actor_id)
      control.generation
    end
  end

  def wait_for_drain(timeout)
    deadline = @clock.call + timeout.to_f
    loop do
      remaining_turns = block_given? ? yield.to_i : @store.active_redis_turn_count
      return true if remaining_turns <= 0
      return false if @clock.call >= deadline

      sleep((deadline - @clock.call).clamp(0.0, DRAIN_POLL_INTERVAL))
    end
  end

  def finalize_switch!(generation:, profile:, actor_id:, action:, drained:)
    @store.with_control_tx do
      control = @store.locked_current
      raise StaleEditError, 'drain_interrupted' unless control.draining? && control.generation == generation

      return record_drain_timeout!(control, profile, actor_id) unless drained

      apply_profile_flip!(control, profile, actor_id, action)
    end
  end

  def record_drain_timeout!(control, profile, actor_id)
    control.update!(draining: false, paused: true, generation: control.generation + 1, updated_by_id: actor_id)
    @store.record_audit!(actor_id: actor_id, action: 'drain_timeout', from_profile_key: control.active_profile_key,
                         to_profile_key: profile.key, profile_fingerprint: profile.fingerprint,
                         generation: control.generation, outcome: 'timeout', reason_code: 'drain_timeout')
    { ok: false, reason_code: 'drain_timeout', control: control }
  end

  def apply_profile_flip!(control, profile, actor_id, action)
    prev_key = control.active_profile_key
    prev_fp = control.active_profile_fingerprint
    control.update!(
      active_profile_key: profile.key, active_profile_fingerprint: profile.fingerprint,
      previous_profile_key: prev_key, previous_profile_fingerprint: prev_fp,
      draining: false, paused: false, generation: control.generation + 1, updated_by_id: actor_id
    )
    @store.record_audit!(actor_id: actor_id, action: action, from_profile_key: prev_key, to_profile_key: profile.key,
                         profile_fingerprint: profile.fingerprint, generation: control.generation, outcome: 'ok')
    { ok: true, control: control }
  end

  def toggle_pause!(paused:, action:, actor_id:, expected_lock_version:)
    @store.with_control_tx do
      control = @store.locked_current
      raise StaleEditError, 'stale_lock_version' unless control.lock_version == expected_lock_version.to_i

      control.update!(paused: paused, draining: false, generation: control.generation + 1, updated_by_id: actor_id)
      @store.record_audit!(actor_id: actor_id, action: action, from_profile_key: control.active_profile_key,
                           to_profile_key: control.active_profile_key, profile_fingerprint: control.active_profile_fingerprint,
                           generation: control.generation, outcome: 'ok')
      control
    end
  end
end
