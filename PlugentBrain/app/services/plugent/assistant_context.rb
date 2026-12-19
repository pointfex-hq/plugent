# frozen_string_literal: true

class Plugent::AssistantContext
  class InvalidContext < StandardError; end
  class AccountUnavailable < StandardError; end

  Shop = Data.define(:id, :name)
  CHANNELS = %w[test_chat].freeze
  MAX_ID = (2**63) - 1

  attr_reader :account_id, :shop_name, :channel, :actor_type

  def self.for_owner_preview(account_id:, actor:)
    account = Plugent::ShopContext.with(account_id: account_id, actor: actor, owner: true) do |resolved|
      Plugent::Assistant::PreviewIdentity.check_owner!(resolved, actor.id)
      Shop.new(resolved.id, resolved.name.dup.freeze)
    end

    identity = Plugent::Assistant::PreviewIdentity.new(account_id: account.id, actor_id: actor.id)
    new(account_id: account.id, shop_name: account.name, identity: identity, channel: 'test_chat', actor_type: :owner_preview)
  end

  def self.valid_account_id?(value)
    value.is_a?(Integer) && value.between?(1, MAX_ID)
  end

  private_class_method :new

  def initialize(account_id:, shop_name:, channel:, actor_type:, identity: nil)
    raise InvalidContext, 'invalid_account_id' unless self.class.valid_account_id?(account_id)
    raise InvalidContext, 'invalid_channel' unless CHANNELS.include?(channel)

    @identity = identity
    @account_id = account_id
    @shop_name = shop_name.to_s.dup.freeze
    @channel = channel.dup.freeze
    @actor_type = actor_type.to_sym
    freeze
  end

  def with_read_access(isolation: nil)
    Account.connection_pool.with_connection do |connection|
      raise 'Plugent assistant context requires a top-level transaction' if connection.transaction_open?

      Account.uncached do
        Account.transaction(isolation: isolation) do
          connection.execute('SET TRANSACTION READ ONLY')
          set_local(connection, 'plugent.runtime_role', 'assistant')
          set_local(connection, 'plugent.account_id', @account_id)
          set_local(connection, 'plugent.actor_id', '')
          account = Account.where(status: :active).find_by(id: @account_id)
          raise AccountUnavailable unless account && account.custom_attributes['marked_for_deletion_at'].blank?

          raise AccountUnavailable unless @identity&.member?

          Plugent::Facts.published { detached(yield Shop.new(account.id, account.name.dup.freeze)) }
        end
      end
    end
  end

  def inspect
    "#<#{self.class.name} account_id=#{@account_id} channel=#{@channel.inspect} actor_type=#{@actor_type.inspect}>"
  end

  private

  def detached(value)
    case value
    when Hash
      value.to_h { |key, item| [detached(key), detached(item)] }
    when Array
      value.map { |item| detached(item) }
    when String, Numeric, Symbol, TrueClass, FalseClass, NilClass, Shop, Plugent::Assistant::ShopPersona
      value
    else
      raise InvalidContext, 'lazy_or_attached_result'
    end
  end

  def set_local(connection, key, value)
    args = [Arel::Nodes.build_quoted(key), Arel::Nodes.build_quoted(value.to_s), Arel::Nodes.build_quoted(true)]
    call = Arel::Nodes::NamedFunction.new('set_config', args)
    connection.select_value(Arel::SelectManager.new.project(call))
  end
end
