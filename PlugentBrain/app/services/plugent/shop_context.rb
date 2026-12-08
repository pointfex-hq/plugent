# frozen_string_literal: true

class Plugent::ShopContext
  class MissingMembership < StandardError; end
  class WriteDenied < StandardError; end
  class DeletionPending < StandardError; end

  def self.with(account_id:, actor:, write: false)
    Account.connection_pool.with_connection do |connection|
      raise 'Plugent shop context requires a top-level transaction' if connection.transaction_open?

      Account.uncached do
        Account.transaction do
          account = resolve_account(account_id, actor.id, write)
          set_local(connection, 'plugent.account_id', account.id)
          set_local(connection, 'plugent.actor_id', actor.id)
          yield account
        end
      end
    end
  end

  def self.resolve_account(account_id, actor_id, write)
    account = Account.where(status: :active).lock(write ? 'FOR UPDATE' : 'FOR SHARE').find_by(id: account_id)
    membership = account&.account_users&.lock('FOR SHARE')&.find_by(user_id: actor_id)
    raise MissingMembership unless membership && (membership.administrator? || membership.agent?)
    raise WriteDenied if write && !membership.administrator?
    raise DeletionPending if write && account.custom_attributes['marked_for_deletion_at'].present?

    account
  end

  def self.set_local(connection, key, value)
    args = [Arel::Nodes.build_quoted(key), Arel::Nodes.build_quoted(value.to_s), Arel::Nodes.build_quoted(true)]
    call = Arel::Nodes::NamedFunction.new('set_config', args)
    connection.select_value(Arel::SelectManager.new.project(call))
  end

  private_class_method :resolve_account, :set_local
end
