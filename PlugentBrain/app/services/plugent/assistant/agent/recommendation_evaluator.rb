# frozen_string_literal: true

class Plugent::Assistant::Agent::RecommendationEvaluator
  BANGLA_DIGITS = '০১২৩৪৫৬৭৮৯'
  ASCII_DIGITS = '0123456789'
  AMOUNT = '((?:\d{1,3}(?:,\d{2,3})+|\d{2,7})(?:\.\d{1,2})?)'
  BUDGET_PATTERN = /
    (?:under|below|within|up\s+to|max|budget(?:\s+of)?|less\s+than)\s*(?:bdt|tk\.?|taka|৳)?\s*#{AMOUNT} |
    (?:৳|bdt|tk\.?)\s*#{AMOUNT}\s*(?:er\s+(?:moddhe|bhitore|vitore|niche)|budget|max|or\s+less|এর\s+(?:মধ্যে|ভিতরে|ভেতরে|নিচে)) |
    #{AMOUNT}\s*(?:taka|tk\.?|bdt|টাকা(?:র)?)?\s*(?:er\s+(?:moddhe|bhitore|vitore|niche)|এর\s+(?:মধ্যে|ভিতরে|ভেতরে|নিচে)|টাকার\s+মধ্যে)
  /ix
  RECOMMEND_INTENT = /
    \b(?:recommend|suggest|which\s+one|better\s+(?:option|choice|within|for)|best\s+(?:option|choice|within|for)|
         something\s+for|gift\s+for|within\s+(?:this\s+)?budget|under\s+\d|kon(?:ta|ti)\s+(?:bhalo|valo|nibo))\b |
    (?<![\p{L}\p{M}])(?:কোনটা\s+ভালো|কোনটি\s+ভালো|সাজেস্ট|রিকমেন্ড|উপহার|বাজেটের\s+মধ্যে)(?![\p{L}\p{M}])
  /ix
  PRICE_REASON_INTENT = /
    \b(?:why\s+(?:is\s+(?:it|this|that|one)|are\s+they)\s+(?:more\s+expensive|costlier|pricier|higher)|
         why\s+does\s+.{1,40}\s+cost\s+more|keno\s+(?:beshi\s+dam|dam\s+beshi))\b |
    কেন\s+(?:দাম\s+বেশি|বেশি\s+দাম)
  /ix
  REASON_UNAVAILABLE = {
    'en' => "The seller's specific reason for the price difference is not listed.",
    'banglish' => 'Damer parthokker nirdishto karon catalogue-e deya nei.',
    'bn' => 'দামের পার্থক্যের নির্দিষ্ট কারণ ক্যাটালগে দেওয়া নেই।'
  }.freeze

  attr_reader :budget_bdt

  def initialize(question, language:)
    @normalized = question.to_s.unicode_normalize(:nfkc).tr(BANGLA_DIGITS, ASCII_DIGITS).downcase
    @language = language == 'mixed' ? 'bn' : language
    @budget_bdt = extract_budget(@normalized)
    @compared = {}
  end

  def record_comparison(item, label, sources)
    return if @compared.size >= 3 && !@compared.key?(item[:id])

    material = item.dig(:custom_fields, 'material').presence
    @compared[item[:id]] = { label: label, price: item[:price_bdt], stock_state: item[:stock_state], material: material, sources: sources }
  end

  def comparison_payload
    return unless @compared.size.between?(2, 3)

    entries = @compared.values.first(3)
    [comparison_text(entries), entries.flat_map { |entry| entry[:sources] }]
  end

  def recommend_intent?
    RECOMMEND_INTENT.match?(@normalized) || @budget_bdt.present?
  end

  def price_reason_intent?
    PRICE_REASON_INTENT.match?(@normalized)
  end

  def eligible_fit?(item, record)
    return false unless recommend_intent? && item[:price_mode] == 'fixed' && record[:stock_state] == 'in_stock'

    price = effective_price(item, record)
    return false unless Plugent::Money.valid?(price)

    @budget_bdt.nil? || BigDecimal(price) <= @budget_bdt
  end

  def fit_text(item, record, label)
    price = effective_price(item, record)
    reasons = fit_reasons(item)
    intro = localized(['Recommended fit', 'Bhalo option', 'ভালো পছন্দ'])
    "#{intro}: #{label} — ৳#{price} (#{reasons.join(', ')})"
  end

  def comparison_text(entries)
    lines = entries.first(3).map { |entry| comparison_line(entry) }
    lines << REASON_UNAVAILABLE.fetch(@language, REASON_UNAVAILABLE['en']) if price_reason_intent?
    lines.join("\n")
  end

  def material_match_text(material, text)
    value = material.to_s.unicode_normalize(:nfkc).downcase.strip.delete_prefix('100% ').strip
    return unless value.match?(/\A[\p{L}\p{M} ]{2,40}\z/)
    return unless @normalized.match?(/\A(?:recommend|suggest) (?:something (?:made of|in) |an? )?#{Regexp.escape(value)}(?: item)?[.!?]?\z/)

    "#{localized(['A material match', 'Material-er mil', 'উপাদানের মিল'])} — #{text}"
  end

  def effective_price(item, record)
    item.equal?(record) ? item[:price_bdt] : record[:effective_price_bdt]
  end

  private

  def extract_budget(text)
    match = BUDGET_PATTERN.match(text)
    return unless match

    raw = match.captures.compact.first&.delete(',')
    BigDecimal(raw) if raw.present?
  end

  def fit_reasons(item)
    parts = [localized(['available', 'stock-e ache', 'স্টকে আছে'])]
    if @budget_bdt
      cap = @budget_bdt.to_i
      parts.unshift(localized(["within your ৳#{cap} budget", "৳#{cap} budget-er moddhe", "৳#{cap} বাজেটের মধ্যে"]))
    end
    material = item.dig(:custom_fields, 'material')
    parts << material if material.is_a?(String) && material.present?
    parts
  end

  def comparison_line(entry)
    stock = Plugent::Assistant::Agent::TurnEvidence::STOCK.fetch(entry[:stock_state], Plugent::Assistant::Agent::TurnEvidence::STOCK['unknown'])
    parts = [entry[:label], price_display(entry), localized(stock)]
    parts << entry[:material] if entry[:material].present?
    parts.join(' — ')
  end

  def price_display(entry)
    return "৳#{entry[:price]}" if Plugent::Money.valid?(entry[:price])

    localized(['quote required', 'dam jante jogajog korun', 'দাম জানতে যোগাযোগ করুন'])
  end

  def localized(values)
    values.fetch({ 'en' => 0, 'banglish' => 1 }.fetch(@language, 2))
  end
end
