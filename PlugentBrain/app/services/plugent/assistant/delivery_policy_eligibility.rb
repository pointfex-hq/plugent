# frozen_string_literal: true

module Plugent::Assistant::DeliveryPolicyEligibility
  module_function

  def qualifying_policies?(account_id:, item_ids: nil)
    scope = Plugent::Facts.source::KnowledgeEntry.eligible_for_assistant(account_id).where(kind: 'delivery')
    ids = normalize_item_ids(item_ids)
    scope = scope.where(catalogue_item_id: [nil, *ids]) if ids.any?
    scope.exists? || option_conditions?(account_id, ids)
  end

  # Until the exact option is known, an option exception can block a fee but cannot set one.
  def option_conditions?(account_id, ids)
    items = Plugent::Facts.source::CatalogueItem.visible_to_assistant(account_id)
    items = items.where(id: ids) if ids.any?
    entries = Plugent::Facts.source::KnowledgeEntry.where(account_id: account_id, kind: 'delivery', catalogue_item_id: items.select(:id))
    Plugent::KnowledgeScope.current(entries, variant_id: :any).exists?
  end

  def unconditional_fee_allowed?(account_id:, item_ids: nil)
    !qualifying_policies?(account_id: account_id, item_ids: item_ids)
  end

  def normalize_item_ids(item_ids)
    Array(item_ids).select { |id| id.is_a?(Integer) && id.positive? }.uniq
  end

  private_class_method :normalize_item_ids
end
