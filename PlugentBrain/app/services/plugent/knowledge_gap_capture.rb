# frozen_string_literal: true

module Plugent::KnowledgeGapCapture
  TOPICS = {
    'warranty' => /\bwarranty\b|ওয়ারেন্টি|ওয়ারেন্টি/i,
    'allergens' => /\ballergen|allerg(?:y|ic)\b|অ্যালার্জি/i,
    'delivery_eta' => /\b(?:delivery date|when will .*deliver|kalke pabo)\b|কবে .*ডেলিভারি|কালকে পাব/i,
    'return_policy' => /\b(?:return|refund) policy\b|ফেরত নীতি/i
  }.freeze

  module_function

  def record(account_id:, actor:, message:, reason:)
    return unless reason == 'evidence_unavailable'

    topics = TOPICS.filter_map { |topic, pattern| topic if pattern.match?(message.to_s) }
    return if topics.empty?

    Plugent::ShopContext.with(account_id: account_id, actor: actor, owner: true, write: true) do
      topics.each { |topic| Plugent::KnowledgeGap.create_or_find_by!(account_id: account_id, topic: topic) }
    end
  rescue Plugent::ShopContext::MissingMembership, Plugent::ShopContext::WriteDenied, ActiveRecord::ActiveRecordError => e
    Rails.logger.warn(event: 'plugent_knowledge_gap_capture_failed', error_class: e.class.name)
  end
end
