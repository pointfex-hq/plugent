# frozen_string_literal: true

module Plugent::Assistant
  class Router
    SKU = /(?<![\p{Alnum}-])[a-z][a-z0-9]*(?:-[a-z0-9]+)*-\d[a-z0-9]*(?![\p{Alnum}-])|(?<![\p{Alnum}-])(?:hidden|secret)-[a-z0-9]+(?![\p{Alnum}-])/i
    FAQ = {
      /open(?:ing)?|hours|closing|friday|খোলা|খোলেন|bondho|kholen|khole|খোলে/i => 'opening',
      /\bcod\b|cash on delivery|ক্যাশ অন ডেলিভারি|payment method/i => 'payment',
      /exchange|\breturn\b|বদল|ফেরত নেন/i => 'return',
      /first.time.*discount|discount.*first.time/i => 'discount'
    }.freeze
    DELIVERY = /deliver[yi]|shipp?ing|\bpatha(?:ben|te|no)\b|\bfee\b|\bcharge\b|ডেলিভারি|ডেলিভারী|চার্জ/i
    STOCK = /\bstock\b|available|\b(?:ache|ase|asen|pawa)\b|আছে|পাওয়া|স্টক|do you have/i
    PRICE = /\bprice\b|how much|\b(?:dam|daam|koto|taka|tk)\b|দাম|মূল্য|কত/i
    VARIANT = /\bsize\s+(xs|s|m|l|xl|xxl)\b|\b(xs|xl|xxl)\b|\b(m|l|s)\s+size\b/i
    COLORS = /\b(black|white|navy)\b|কালো|সাদা/i
    EARLY_ROUTES = {
      /\[photo:|\bsticker\b|স্টিকার|location pin|লোকেশন পিন/i => 'media',
      /\[voice note:|voice note|ভয়েস নোট/i => 'voice',
      /booking|appointment|i.d like to book|কাজ একসাথে করালে|আমার ফোনটা কই/i => 'human',
      /order id|order status|অর্ডার কখন/i => 'order_status',
      /complete address|পূর্ণ ঠিকানা|address complete|ঠিকানা.{0,30}(?:হবে|যথেষ্ট)|(?:mirpur|মিরপুর).{0,25}(?:address|ঠিকানা)/i => 'address',
      /referral|story|স্টোরি|\bad\b|বিজ্ঞাপন|\bconfirm\b|\A(?:হ্যাঁ|হ্যা)[?.!\s]*\z/i => 'clarify_product',
      /difference between|better|দ্বিতীয়টার|কম দামের|kom dam|\bbudget\b|takar moddhe/i => 'unsupported'
    }.freeze

    def language_for(message)
      text = message.is_a?(String) && message.valid_encoding? ? message : ''
      return mixed?(text) ? 'mixed' : 'bn' if text.match?(/[\u0980-\u09ff]/)
      return 'banglish' if text.match?(/\b(?:koto|koyta|ki|ache|ase|amader|apnader|koren|hobe|kharap|bhai|kisu|eta|oita|ei|dam|taka|moddhe|ta|tora|kal|bikel|lagbe|kivabe|kom|dekh|porbe)\b/i)

      'en'
    end

    def call(message, context: {})
      text = message.unicode_normalize(:nfkc).downcase.squish
      sku = text.tr('০১২৩৪৫৬৭৮৯', '0-9').gsub('শার্ট-', 'shirt-')[SKU]
      item = context[:item_id]
      issue = EARLY_ROUTES.find { |pattern, _value| pattern.match?(text) }&.last
      issue = nil if issue == 'clarify_product' && item && text.match?(/story|\bad\b|স্টোরি|বিজ্ঞাপন/i)
      return { intent: issue } if issue

      faq = FAQ.find { |pattern, _topic| pattern.match?(text) }&.last
      return { intent: 'faq', query: faq } if faq
      if DELIVERY.match?(text)
        return { intent: 'delivery', zone_alias: context[:verified_area] || mapped_area(text) }
      end

      size = text.match(VARIANT)&.captures&.compact&.first
      size ||= 'm' if text.match?(/এম\s+সাইজ/)
      color = text[COLORS]
      intent = STOCK.match?(text) || (item && (size || color)) ? 'stock' : 'price' if PRICE.match?(text) || STOCK.match?(text) || sku || (item && (size || color))
      named_lookup = text.match?(/\b(?:find|show|dekhan|dekhen)\b|দেখান|লুকানো পণ্য|অন্য দোকানের পণ্য|\bkache\s+[\p{L}\p{M}]+\s+ache/i)
      intent ||= 'lookup' if named_lookup
      intent = "variant_#{intent}" if %w[price stock].include?(intent) && (size || color)
      { intent: intent, query: sku, item_id: sku ? nil : item, lexical: sku || item ? nil : text,
        named_lookup: named_lookup, variant_options: { size: size, color: color }.compact }
    end

    private

    def mixed?(text)
      text.scan(/[a-z]{2,}/i).any?
    end

    def mapped_area(text)
      entries = JSON.parse(Rails.root.join('config/plugent_delivery_zones.json').read).fetch('entries')
      hits = entries.filter_map do |entry|
        entry.fetch('aliases').find do |name|
          text.match?(/(?<![\p{L}\p{M}\p{N}])#{Regexp.escape(name.unicode_normalize(:nfkc).downcase)}(?![\p{L}\p{M}\p{N}])/)
        end
      end
      hits.first if hits.one?
    end
  end
end
