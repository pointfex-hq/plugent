# frozen_string_literal: true

# Database contexts for indexing one shop. Reads see the published rows the assistant can see, in a read-only
# transaction. Writes use the indexer policy on plugent.search_embeddings, which allows that one shop and nothing
# else, so a background job never acts as the shop owner.
class Plugent::SearchIndex::Context
  class AccountUnavailable < StandardError; end

  def initialize(account_id)
    raise ArgumentError, 'invalid account id' unless Plugent::AssistantContext.valid_account_id?(account_id)

    @account_id = account_id
  end

  def read(&)
    transaction(role: 'assistant', read_only: true) { Plugent::Facts.published(&) }
  end

  def write(&)
    transaction(role: 'indexer', read_only: false, &)
  end

  private

  def transaction(role:, read_only:)
    Account.connection_pool.with_connection do |connection|
      raise 'Plugent search index context requires a top-level transaction' if connection.transaction_open?

      Account.uncached do
        Account.transaction do
          connection.execute('SET TRANSACTION READ ONLY') if read_only
          set_local(connection, 'plugent.runtime_role', role)
          set_local(connection, 'plugent.account_id', @account_id)
          set_local(connection, 'plugent.actor_id', '')
          check_account!
          yield
        end
      end
    end
  end

  def check_account!
    account = Account.where(status: :active).find_by(id: @account_id)
    raise AccountUnavailable unless account && account.custom_attributes['marked_for_deletion_at'].blank?
  end

  def set_local(connection, name, value)
    connection.select_value("SELECT set_config(#{connection.quote(name)}, #{connection.quote(value.to_s)}, true)")
  end
end
