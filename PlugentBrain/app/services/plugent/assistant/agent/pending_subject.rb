# frozen_string_literal: true

# Buyer intent only: an unresolved SKU is never a verified product or a proposed cart.
module Plugent::Assistant::Agent::PendingSubject
  OPERATIONAL = (Plugent::Assistant::OfflineResponder::OUTAGE_REASONS + %w[invalid_output turn_timeout budget_exhausted]).freeze

  module_function

  def sanitize(value)
    return unless value.is_a?(Hash) && value.keys == ['sku']

    sku = value['sku']
    return unless sku.is_a?(String) && sku.length <= 80
    return unless Plugent::Assistant::Agent::VariantMatcher.extract_skus(sku) == [sku]

    { 'sku' => sku }
  end

  def capture(message, result, previous: {})
    return unless eligible_result?(result)
    return if message.to_s.match?(/\b(?:not|never|don['’]?t)\b|নয়|নয়|চাই না/i)

    skus = Plugent::Assistant::Agent::VariantMatcher.extract_skus(message)
    return unless skus.one?
    return if result[:reason_code] != 'evidence_unavailable' && known_subject?(previous, skus.first)

    { 'sku' => skus.first }
  end

  def eligible_result?(result)
    result[:outcome] == 'safe_fallback' && (result[:reason_code] == 'evidence_unavailable' || OPERATIONAL.include?(result[:reason_code]))
  end

  def known_subject?(previous, sku)
    known = previous.to_h.deep_stringify_keys
    [known.dig('selected_item', 'sku').to_s.downcase, known.dig('pending_subject', 'sku')].include?(sku)
  end

  def for_follow_up(message, state)
    return unless follow_up?(message)

    sanitize(state.to_h.deep_stringify_keys['pending_subject'])&.fetch('sku')
  end

  def follow_up?(message)
    text = message.to_s.unicode_normalize(:nfkc).strip
    selected = Plugent::Assistant::OfflinePatterns.match(text)&.dig(:use_selected)
    short = /\A(?:any\s+)?(?:stock|price|material|warranty)(?:\s+(?:now|again|please))?[?!.।]*\z/i.match?(text)
    pronoun = /\b(?:it|this\s+item|that\s+item|etar|oitar)\b|এটার|ওটার|এটির|ওটির/i.match?(text)
    !!(selected || short || pronoun)
  end
end
