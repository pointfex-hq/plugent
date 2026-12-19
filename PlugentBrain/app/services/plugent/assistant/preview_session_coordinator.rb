# frozen_string_literal: true

module Plugent::Assistant::PreviewSessionCoordinator
  LOCK_TIMEOUT_MS = 1500

  module_function

  def lock_key(account_id:, actor_id:, session_key:)
    Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor_id).active(session_key)
  end

  def lock_ids(key)
    Digest::SHA256.digest(key.to_s).unpack('l>2')
  end

  def acquire_in_transaction!(connection, key, timeout_ms: LOCK_TIMEOUT_MS)
    return if key.blank?

    k1, k2 = lock_ids(key)
    set_local_timeout(connection, timeout_ms)
    call = Arel::Nodes::NamedFunction.new(
      'pg_advisory_xact_lock',
      [Arel::Nodes.build_quoted(k1), Arel::Nodes.build_quoted(k2)]
    )
    connection.select_value(Arel::SelectManager.new.project(call))
  end

  def with_session_lock(key, timeout_ms: LOCK_TIMEOUT_MS)
    return yield if key.blank?

    Account.connection_pool.with_connection do |connection|
      Account.uncached do
        Account.transaction(requires_new: connection.transaction_open?) do
          acquire_in_transaction!(connection, key, timeout_ms: timeout_ms)
          yield
        end
      end
    end
  end

  def with_preview_session_lock(account_id:, actor_id:, session_key:, timeout_ms: LOCK_TIMEOUT_MS, &)
    key = lock_key(account_id: account_id, actor_id: actor_id, session_key: session_key)
    with_session_lock(key, timeout_ms: timeout_ms, &)
  end

  def cancel_locked(account_id:, actor_id:)
    raw = yield(:peek)
    session_key = parse_session_key(raw)
    return yield(:cancel) unless session_key

    with_preview_session_lock(account_id: account_id, actor_id: actor_id, session_key: session_key) { yield(:cancel, session_key) }
  end

  def verify_session_token(token, account_id:, actor_id:)
    verifier = Rails.application.message_verifier('plugent_test_chat')
    data = verifier.verified(token) if token.is_a?(String) && token.bytesize <= 600
    scope = Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor_id)
    return data[2] if data.is_a?(Array) && data.size == 3 && data.take(2) == [account_id, actor_id] && scope.valid_session?(data[2])

    raise Plugent::RequestError.new(:not_found, 'turn_not_found', ['preview_session_id'])
  end

  def valid_id(id, field)
    return id.downcase if id.is_a?(String) && Plugent::Assistant::PreviewTurns::UUID.match?(id)

    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', [field])
  end

  def admit_locked(account_id:, actor_id:, session_key:, prior:, &)
    return yield unless prior

    with_preview_session_lock(account_id: account_id, actor_id: actor_id, session_key: session_key, &)
  end

  def parse_session_key(raw)
    JSON.parse(raw, symbolize_names: true)[:session_key] if raw
  rescue JSON::ParserError
    nil
  end

  def set_local_timeout(connection, timeout_ms)
    ms = Integer(timeout_ms)
    raise ArgumentError, 'invalid_lock_timeout' unless ms.positive?

    args = [Arel::Nodes.build_quoted('lock_timeout'), Arel::Nodes.build_quoted("#{ms}ms"), Arel::Nodes.build_quoted(true)]
    connection.select_value(Arel::SelectManager.new.project(Arel::Nodes::NamedFunction.new('set_config', args)))
  end

  private_class_method :set_local_timeout, :parse_session_key
end
