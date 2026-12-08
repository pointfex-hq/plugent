# frozen_string_literal: true

class Plugent::ShopContext
  class MissingMembership < StandardError; end
  class WriteDenied < StandardError; end
  class DeletionPending < StandardError; end

  def self.with(account_id:, actor:, write: false, owner: false)
    Account.connection_pool.with_connection do |connection|
      raise 'Plugent shop context requires a top-level transaction' if connection.transaction_open?

      Account.uncached do
        Account.transaction do
          account = resolve_account(account_id, actor.id, write, owner)
          set_local(connection, 'plugent.account_id', account.id)
          set_local(connection, 'plugent.actor_id', actor.id)
          yield account
        end
      end
    end
  end

  def self.mark_data_started!(account)
    account.update!(plugent_catalogue_started: true) unless account.plugent_catalogue_started?
  end

  def self.resolve_account(account_id, actor_id, write, owner)
    account = Account.where(status: :active).lock(write ? 'FOR UPDATE' : 'FOR SHARE').find_by(id: account_id)
    raise MissingMembership unless account

    membership = account.account_users.lock('FOR SHARE').find_by(user_id: actor_id)
    raise MissingMembership unless membership&.role.in?(%w[administrator agent])

    raise WriteDenied if owner && !membership.administrator?
    require_write_access(account, membership) if write
    account
  end

  def self.require_write_access(account, membership)
    raise WriteDenied unless membership.administrator?
    raise DeletionPending if account.custom_attributes['marked_for_deletion_at'].present?
  end

  def self.set_local(connection, key, value)
    args = [Arel::Nodes.build_quoted(key), Arel::Nodes.build_quoted(value.to_s), Arel::Nodes.build_quoted(true)]
    call = Arel::Nodes::NamedFunction.new('set_config', args)
    connection.select_value(Arel::SelectManager.new.project(call))
  end

  private_class_method :resolve_account, :require_write_access, :set_local
end
