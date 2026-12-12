# frozen_string_literal: true

class Plugent::AssistantContext
  class InvalidContext < StandardError; end
  class AccountUnavailable < StandardError; end

  CHANNELS = %w[test_chat web facebook instagram].freeze
  MAX_ID = (2**63) - 1

  attr_reader :account_id, :shop_name, :channel, :actor_type

  def self.for_owner_preview(account_id:, actor:)
    account = Plugent::ShopContext.with(account_id: account_id, actor: actor, owner: true) do |resolved|
      raise Plugent::ShopContext::DeletionPending if resolved.custom_attributes['marked_for_deletion_at'].present?

      resolved
    end

    new(account_id: account.id, shop_name: account.name, channel: 'test_chat', actor_type: :owner_preview)
  end

  def self.for_account(account_id:, channel:)
    raise InvalidContext, 'invalid_account_id' unless valid_account_id?(account_id)
    raise InvalidContext, 'invalid_channel' unless CHANNELS.include?(channel)

    account = Account.where(status: :active).find_by(id: account_id)
    raise AccountUnavailable unless account && account.custom_attributes['marked_for_deletion_at'].blank?

    new(account_id: account.id, shop_name: account.name, channel: channel, actor_type: :service)
  end

  def self.valid_account_id?(value)
    value.is_a?(Integer) && value.between?(1, MAX_ID)
  end

  def initialize(account_id:, shop_name:, channel:, actor_type:)
    raise InvalidContext, 'invalid_account_id' unless self.class.valid_account_id?(account_id)
    raise InvalidContext, 'invalid_channel' unless CHANNELS.include?(channel)

    @account_id = account_id
    @shop_name = shop_name.to_s.dup.freeze
    @channel = channel.dup.freeze
    @actor_type = actor_type.to_sym
    freeze
  end

  def with_read_access
    Account.connection_pool.with_connection do |connection|
      raise 'Plugent assistant context requires a top-level transaction' if connection.transaction_open?

      Account.uncached do
        Account.transaction do
          connection.execute('SET TRANSACTION READ ONLY')
          set_local(connection, 'plugent.runtime_role', 'assistant')
          set_local(connection, 'plugent.account_id', @account_id)
          set_local(connection, 'plugent.actor_id', '')
          account = Account.where(status: :active).find_by(id: @account_id)
          raise AccountUnavailable unless account && account.custom_attributes['marked_for_deletion_at'].blank?

          yield account
        end
      end
    end
  end

  def inspect
    "#<#{self.class.name} account_id=#{@account_id} channel=#{@channel.inspect} actor_type=#{@actor_type.inspect}>"
  end

  private

  def set_local(connection, key, value)
    args = [Arel::Nodes.build_quoted(key), Arel::Nodes.build_quoted(value.to_s), Arel::Nodes.build_quoted(true)]
    call = Arel::Nodes::NamedFunction.new('set_config', args)
    connection.select_value(Arel::SelectManager.new.project(call))
  end
end
