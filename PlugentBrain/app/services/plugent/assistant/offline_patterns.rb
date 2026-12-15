# frozen_string_literal: true

module Plugent::Assistant::OfflinePatterns
  MAX_CHARS = 120
  SKU = /(?<sku>[A-Za-z]{2,12}-[A-Za-z0-9]{1,12})/
  LOC = /(?<loc>[^?,;!।]{2,40})/

  COMPOUND = /[!?।].+\S|[;\n]|\b(?:and|also|plus|or|but|ar|ebong|kintu|abr|abar)\b|এবং|আর|কিন্তু|আবার|ছাড়াও/i
  DISALLOWED = /\b(?:last\s*price|discount|less|kom\s*hobe|komano|offer|chera|damaged|broken|wrong|problem|issue|
    return|refund|exchange|complaint|order|ager|actually|not\s+that|onno|recommend|suggest|best|under|below|
    budget|compare|vs|how\s+many|koyta|koita|koto\s*gulo)\b|
    কমানো|কম\s*হবে|ডিসকাউন্ট|ছেড়া|ছেঁড়া|ফাটা|নষ্ট|ভুল|রিটার্ন|রিফান্ড|অর্ডার|আগের|অন্য|কম্পেয়ার|কয়টা|কয়টা|কতগুলো/ix

  SKU_PRICE = [
    /\A(?:what(?:'s|\s+is)\s+(?:the\s+)?)?price\s+(?:of|for)\s+#{SKU}\??\z/i,
    /\A#{SKU}\s+price\??\z/i,
    /\A#{SKU}(?:\s+er)?\s+(?:dam|daam|price)\s*(?:koto)?\??\z/i,
    /\A#{SKU}(?:-?এর)?\s+দাম\s*(?:কত)?[?।]?\z/i
  ].freeze

  SELECTED_PRICE = [
    /\A(?:what(?:'s|\s+is)\s+(?:the\s+)?)?price\s+of\s+(?:this\s+item|it)(?:\s+again)?\??\z/i,
    /\A(?:what(?:'s|\s+is)\s+(?:the\s+)?)?price\??\z/i,
    /\A(?:etar|etir|er|itar)\s+(?:dam|daam|price)\s*(?:koto)?\??\z/i,
    /\A(?:এটার|এটির|এর)?\s*দাম\s*কত[?।]?\z/i
  ].freeze

  SKU_AVAILABILITY = [
    /\A(?:is\s+)?#{SKU}\s+(?:available|in\s+stock)\??\z/i,
    /\A#{SKU}\s+(?:ache|ase|available|stock(?:\s+e)?\s+(?:ache|ase))\??\z/i,
    /\A#{SKU}\s+(?:আছে|পাওয়া\s*যাবে|পাওয়া\s*যাবে|স্টকে\s*আছে|এভেইলেবল)(?:\s*কি|\s*কিনা)?[?।]?\z/i
  ].freeze

  SELECTED_AVAILABILITY = [
    /\A(?:is\s+(?:it|this)\s+)?(?:available|in\s+stock)\??\z/i,
    /\A(?:eta\s+)?(?:available|stock(?:\s+e)?\s+(?:ache|ase)|ache\s+ki)\??\z/i,
    /\A(?:এটা\s+)?(?:আছে\s*কি|স্টকে\s*আছে(?:\s*কি)?|পাওয়া\s*যাবে(?:\s*কি)?|পাওয়া\s*যাবে(?:\s*কি)?)[?।]?\z/i
  ].freeze

  DELIVERY_FEE = [
    /\A(?:what(?:'s|\s+is)\s+(?:the\s+)?)?delivery\s+(?:fee|charge)\s+(?:to|in|for)\s+#{LOC}\??\z/i,
    /\A#{LOC}(?:\s+e|\s+er)?\s+delivery\s+(?:fee|charge)\s*(?:koto)?\??\z/i,
    /\Adelivery\s+(?:fee|charge)\s+#{LOC}(?:\s+e)?\s*(?:koto)?\??\z/i,
    /\A#{LOC}(?:-?এ|-?এর|\s+এ)?\s*ডেলিভারি\s*(?:চার্জ|ফি)\s*(?:কত)?[?।]?\z/i
  ].freeze

  module_function

  def match(raw_message)
    text = raw_message.to_s.strip.gsub(/\s+/, ' ')
    return if text.empty? || text.length > MAX_CHARS
    return if COMPOUND.match?(text) || DISALLOWED.match?(text)

    match_sku(text) || match_selected(text) || match_delivery(text)
  end

  def match_sku(text)
    SKU_PRICE.each do |pattern|
      match = pattern.match(text)
      return { intent: :price, sku: match[:sku] } if match
    end
    SKU_AVAILABILITY.each do |pattern|
      match = pattern.match(text)
      return { intent: :availability, sku: match[:sku] } if match
    end
    nil
  end

  def match_selected(text)
    return { intent: :price, use_selected: true } if SELECTED_PRICE.any? { |pattern| pattern.match?(text) }
    return { intent: :availability, use_selected: true } if SELECTED_AVAILABILITY.any? { |pattern| pattern.match?(text) }

    nil
  end

  def match_delivery(text)
    DELIVERY_FEE.each do |pattern|
      match = pattern.match(text)
      next unless match

      location = match[:loc].to_s.strip
      return { intent: :delivery_fee, location: location } if location.present?
    end
    nil
  end
end
