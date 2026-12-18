# frozen_string_literal: true

class Plugent::Assistant::LlmControlStore
  SINGLETON_KEY = 'default'

  def with_control_tx(role: 'super_admin')
    Account.connection_pool.with_connection do |connection|
      Account.uncached do
        Account.transaction(requires_new: connection.transaction_open?) do
          set_local(connection, 'plugent.runtime_role', role)
          set_local(connection, 'plugent.actor_id', '')
          yield
        end
      end
    end
  end

  def current(role: 'assistant')
    with_control_tx(role: role) { find_or_create_singleton!(lock: false) }
  end

  def locked_current
    find_or_create_singleton!(lock: true)
  end

  def paused?
    row = current(role: 'assistant')
    row.paused? || row.draining?
  rescue ActiveRecord::ActiveRecordError, PG::Error
    true
  end

  def generation_matches?(expected_generation)
    return true if expected_generation.nil?

    current(role: 'assistant').generation == expected_generation.to_i
  rescue ActiveRecord::ActiveRecordError, PG::Error
    false
  end

  def active_redis_turn_count(redis: default_redis)
    # During cutover old workers must drain. Never read their payloads.
    count = redis.scan_each(match: Plugent::Assistant::PreviewKeys::LEGACY_ACTIVE_PATTERN, count: 100).count
    cursor = '0'
    loop do
      cursor, keys = redis.scan(cursor, match: Plugent::Assistant::PreviewKeys::ACTIVE_PATTERN, count: 100)
      keys.each { |active_key| count += 1 if live_active_turn?(redis, active_key) }
      break if cursor == '0'
    end
    count
  rescue Redis::BaseError
    1 # An unreadable queue cannot prove a successful drain.
  end

  def live_active_turn?(redis, active_key)
    turn_id = redis.get(active_key)
    return false unless turn_id

    turn_key = Plugent::Assistant::PreviewKeys.turn_for_active(active_key, turn_id)
    return true unless turn_key

    raw = redis.eval(Plugent::Assistant::PreviewTurnScripts::READ, keys: [turn_key])
    parsed = raw && JSON.parse(raw)
    parsed.is_a?(Hash) && %w[queued running].include?(parsed['status'])
  rescue JSON::ParserError
    true
  end

  def recent_audits(limit: 20)
    with_control_tx(role: 'super_admin') do
      Plugent::LlmControlAudit.order(id: :desc).limit(limit).to_a
    end
  end

  def record_audit!(attrs)
    Plugent::LlmControlAudit.create!(attrs)
  end

  private

  def find_or_create_singleton!(lock:)
    scope = lock ? Plugent::LlmRuntimeControl.lock('FOR UPDATE') : Plugent::LlmRuntimeControl
    row = scope.find_by(singleton_key: SINGLETON_KEY)
    return row if row

    Plugent::LlmRuntimeControl.transaction(requires_new: true) do
      Plugent::LlmRuntimeControl.create!(singleton_key: SINGLETON_KEY)
    end
    scope.find_by!(singleton_key: SINGLETON_KEY)
  rescue ActiveRecord::RecordNotUnique
    scope.find_by!(singleton_key: SINGLETON_KEY)
  end

  def set_local(connection, key, value)
    args = [Arel::Nodes.build_quoted(key), Arel::Nodes.build_quoted(value.to_s), Arel::Nodes.build_quoted(true)]
    call = Arel::Nodes::NamedFunction.new('set_config', args)
    connection.select_value(Arel::SelectManager.new.project(call))
  end

  def default_redis
    Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
  end
end
