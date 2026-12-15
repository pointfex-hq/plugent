# frozen_string_literal: true

module Plugent::Assistant::DeliveryPolicyEligibility
  module_function

  def qualifying_policies?(account_id:, item_ids: nil)
    scope = Plugent::KnowledgeEntry.eligible_for_assistant(account_id).where(kind: 'delivery')
    ids = normalize_item_ids(item_ids)
    scope = scope.where(catalogue_item_id: [nil, *ids]) if ids.any?
    scope.exists?
  end

  def unconditional_fee_allowed?(account_id:, item_ids: nil)
    !qualifying_policies?(account_id: account_id, item_ids: item_ids)
  end

  def normalize_item_ids(item_ids)
    Array(item_ids).select { |id| id.is_a?(Integer) && id.positive? }.uniq
  end

  private_class_method :normalize_item_ids
end
