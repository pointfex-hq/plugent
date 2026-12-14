# frozen_string_literal: true

class Plugent::Assistant::AttemptReconciler
  DEFAULT_STALE_AFTER_SECONDS = 180

  def initialize(ledger: Plugent::Assistant::SpendLedger.new, clock: -> { Time.current })
    @ledger = ledger
    @clock = clock
  end

  def reconcile(account_ids: nil, stale_after_seconds: DEFAULT_STALE_AFTER_SECONDS, &requeue)
    cutoff = @clock.call - stale_after_seconds.to_i
    ids = account_ids.nil? ? active_account_ids : Array(account_ids).map(&:to_i).uniq
    counts = { cancelled: 0, marked_unknown: 0, requeued: 0 }
    ids.each { |account_id| reconcile_account(account_id, cutoff, counts, &requeue) }
    counts
  end

  private

  def active_account_ids
    Account.where(status: 0).pluck(:id)
  end

  def reconcile_account(account_id, cutoff, counts, &requeue)
    stranded = load_stranded_attempts(account_id, cutoff)
    stranded.each do |attempt|
      if attempt.state == 'dispatching'
        @ledger.settle!(account_id: account_id, attempt_id: attempt.id, usage: nil, failure_class: 'unknown')
        counts[:marked_unknown] += 1
      elsif @ledger.cancel_before_dispatch!(account_id: account_id, attempt_id: attempt.id)
        counts[:cancelled] += 1
        counts[:requeued] += 1 if requeue&.call(attempt)
      end
    end
  end

  def load_stranded_attempts(account_id, cutoff)
    Account.connection_pool.with_connection do |connection|
      Account.uncached do
        Account.transaction(requires_new: connection.transaction_open?) do
          set_local(connection, 'plugent.runtime_role', 'assistant')
          set_local(connection, 'plugent.account_id', account_id)
          set_local(connection, 'plugent.actor_id', '')
          Plugent::LlmAttemptLedger.where(account_id: account_id, state: %w[reserved dispatching])
                                   .where(Plugent::LlmAttemptLedger.arel_table[:updated_at].lt(cutoff))
                                   .order(:id)
                                   .to_a
        end
      end
    end
  end

  def set_local(connection, key, value)
    args = [Arel::Nodes.build_quoted(key), Arel::Nodes.build_quoted(value.to_s), Arel::Nodes.build_quoted(true)]
    call = Arel::Nodes::NamedFunction.new('set_config', args)
    connection.select_value(Arel::SelectManager.new.project(call))
  end
end
