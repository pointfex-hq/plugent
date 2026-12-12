# frozen_string_literal: true

class Plugent::Assistant::ProviderCircuit
  FAILURE_LIMIT = 3
  COOLDOWN_SECONDS = 30

  def initialize
    @lock = Mutex.new
    @states = {}
  end

  def admit(key, now)
    @lock.synchronize do
      state = (@states[key] ||= { failures: 0, generation: 0 })
      return state[:generation] unless state[:retry_at]
      return if state[:trial] || now < state[:retry_at]

      state[:trial] = true
      state[:generation]
    end
  end

  def record(key, permit:, healthy:, now:)
    @lock.synchronize do
      state = @states.fetch(key)
      return unless state[:generation] == permit

      if healthy
        @states[key] = { failures: 0, generation: permit }
      else
        state[:failures] += 1
        if state[:failures] >= FAILURE_LIMIT
          state[:retry_at] = now + COOLDOWN_SECONDS
          state[:trial] = false
          state[:generation] += 1
        end
      end
    end
  end

  def cancel(key, permit:)
    @lock.synchronize do
      state = @states.fetch(key)
      state[:trial] = false if state[:generation] == permit
    end
  end
end
