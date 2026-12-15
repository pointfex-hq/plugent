# frozen_string_literal: true

module Plugent::KnowledgeGapCapture
  TOPICS = {
    'warranty' => /\bwarranty|guarant(?:ee|y)\b|\b(?:warenti|warrenty|garanty)\b|ওয়ারেন্টি|ওয়ারেন্টি|গ্যারান্টি/i,
    'allergens' => /\b(?:allerg(?:en|ens|y|ic)|peanut|peanuts|nut|nuts|gluten|dairy|sesame|badam|alergy)\b|অ্যালার্জি|এলার্জি|বাদাম(?![ীি])/i,
    'delivery_eta' => /\b(?:delivery\s+(?:date|time)|when\s+will\s+.*deliver|how\s+many\s+days|koto\s*din|kobe\s+.*pabo|kalke\s+pabo|kal\s+pabo)\b|
                      কবে\s*.*ডেলিভারি|কত\s*দিন|কালকে\s*পাব|কবে\s*পাব/ix,
    'return_policy' => /\b(?:return|refund|exchange)\s*(?:policy|kora|korbo|hobe|jabe)?\b|ফেরত|রিটার্ন|রিফান্ড|বদলানো/i
  }.freeze
  ACCEPTED_ANSWER_REASONS = %w[agent_answer offline_verified_answer].freeze

  module_function

  def detect_topics(message)
    text = message.to_s
    TOPICS.filter_map { |topic, pattern| topic if pattern.match?(text) }
  end

  def record(account_id:, actor:, message:, reason:, missing_topics: nil)
    topics = resolve_topics(message, reason, missing_topics)
    return if topics.empty?

    Plugent::ShopContext.with(account_id: account_id, actor: actor, owner: true, write: true) do
      topics.each { |topic| Plugent::KnowledgeGap.create_or_find_by!(account_id: account_id, topic: topic) }
    end
  rescue Plugent::ShopContext::MissingMembership, Plugent::ShopContext::WriteDenied, ActiveRecord::ActiveRecordError => e
    Rails.logger.warn(event: 'plugent_knowledge_gap_capture_failed', error_class: e.class.name)
  end

  def resolve_topics(message, reason, missing_topics)
    topics = ACCEPTED_ANSWER_REASONS.include?(reason.to_s) ? (Array(missing_topics).map(&:to_s) & TOPICS.keys).uniq : []
    topics.any? || reason != 'evidence_unavailable' ? topics : detect_topics(message)
  end

  private_class_method :resolve_topics
end
