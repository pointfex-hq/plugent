# frozen_string_literal: true

# Server-owned identity. Never cache a positive access decision on it.
class Plugent::Assistant::PreviewIdentity
  attr_reader :account_id, :actor_id

  def initialize(account_id:, actor_id:)
    raise ArgumentError, 'invalid preview identity' unless [account_id, actor_id].all? { |id| Plugent::AssistantContext.valid_account_id?(id) }

    @account_id = account_id
    @actor_id = actor_id
    freeze
  end

  # Called within ShopContext after locking the active account and administrator membership.
  def self.check_owner!(account, actor_id)
    raise Plugent::ShopContext::DeletionPending if account.custom_attributes['marked_for_deletion_at'].present?
    raise Plugent::ShopContext::WriteDenied unless User.find_by(id: actor_id)&.active_for_authentication?
  end

  def authorized?
    Account.uncached do
      account = Account.where(status: :active).find_by(id: account_id)
      account.present? && account.custom_attributes['marked_for_deletion_at'].blank? && member?
    end
  end

  # Also used inside assistant read-only transactions and dispatch locks. Never nest ShopContext here.
  def member?
    AccountUser.exists?(account_id: account_id, user_id: actor_id, role: :administrator) &&
      User.find_by(id: actor_id)&.active_for_authentication? == true
  end
end
