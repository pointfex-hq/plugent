# frozen_string_literal: true

class Plugent::Assistant::Agent::RecommendationEvaluator
  BANGLA_DIGITS = '০১২৩৪৫৬৭৮৯'
  ASCII_DIGITS = '0123456789'
  K_AMOUNT = '(?<![,\d.])(\d{1,3}(?:\.\d{1,2})?)\s*k(?![\p{L}\p{N}_.,-])'
  PLAIN_AMOUNT = '(?<![,\d.])((?:\d{1,3}(?:,\d{3})+|\d{1,2}(?:,\d{2})*,\d{3}|\d{2,7})(?:\.\d{1,2})?)(?![\p{L}\p{N}_.,-])'
  CAP_PREFIX = '\b(?:under|below|within|up\s+to|max(?:imum)?|budget(?:\s+of)?|cap\s+(?:of|at)|less\s+than)\s*(?:bdt|tk\.?|taka|৳)?\s*'
  CAP_SUFFIX = [
    '\s*(?:taka|tk\.?|bdt|টাকা(?:র)?)?\s*',
    '(?:(?:er|takar)\s+(?:moddhe|bhitore|vitore|niche)\b|budget|max|or\s+less|',
    'এর\s+(?:মধ্যে|ভিতরে|ভেতরে|নিচে)|টাকার\s+(?:মধ্যে|নিচে)|টাকা\s+বা\s+কম)'
  ].join
  K_BUDGET_PATTERN = %r{
    #{CAP_PREFIX}#{K_AMOUNT}(?:\s*(?:bdt|tk\.?|taka|টাকা))?(?!\s*(?:[-–—/]|to|or)\s*\d)|
    (?:৳|bdt|tk\.?)?\s*#{K_AMOUNT}#{CAP_SUFFIX}
  }ix
  PLAIN_BUDGET_PATTERN = %r{
    #{CAP_PREFIX}#{PLAIN_AMOUNT}(?:\s*(?:bdt|tk\.?|taka|টাকা))?
    (?!\s*(?:[-–—/]|to|or)\s*\d|\s*(?:days?|hours?|mins?|minutes?|weeks?|months?|cm|mm|inch))|
    (?:৳|bdt|tk\.?)?\s*#{PLAIN_AMOUNT}#{CAP_SUFFIX}
  }ix
  AMBIGUOUS_BUDGET = %r{
    \b\d[\d,.]*\s*k?\s*(?:[-–—/]|to|or)\s*\d|
    \b\d[\d,.]*\s*(?:k-?ish|ish|m|lakh|lac|cr|crore|hundred|thousand)\b|
    ~|\b(?:around|about|roughly|maybe)\s*(?:bdt|tk\.?|taka|৳)?\s*\d
  }ix
  FOREIGN_CURRENCY = /[$€£₹]|\b(?:usd|eur|gbp|inr|aud|cad|dollars?|euros?|pounds?|rupees?)\b/i
  BUDGET_CUE = /
    \btakar\s+(?:moddhe|bhitore|vitore|niche)\b|
    \b(?:budget|(?:price|spending)\s+(?:cap|limit|range)|cap\s+(?:of|at))\b|বাজেট|
    \b(?:under|below|within|up\s+to|max(?:imum)?|less\s+than)\s+
    (?!\d+\s*(?:days?|hours?|mins?|minutes?|weeks?|months?|years?|cm|mm|inch))
    (?:~?\s*(?:bdt|tk\.?|taka|৳)?\s*
       (?:\d|(?:one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|
          eighteen|nineteen|twenty|half|a\s+grand|couple|der|dedh)\b)|(?:bdt|tk\.?|taka|৳|#{FOREIGN_CURRENCY}))|
    (?:bdt|tk\.?|taka|৳|টাকা(?:র)?|হাজার|hajar)\s*(?:er\s+(?:moddhe|bhitore|vitore|niche)|এর\s+(?:মধ্যে|ভিতরে|ভেতরে|নিচে))|
    টাকার\s+(?:মধ্যে|নিচে)|টাকা\s+বা\s+কম
  /ix
  RECOMMEND_INTENT = /
    \b(?:recommend|suggest|which\s+one|better\s+(?:option|choice|within|for)|best\s+(?:option|choice|within|for)|
         something\s+for|gift\s+for|within\s+(?:this\s+)?budget|under\s+(?:bdt|tk\.?|taka|৳)?\s*\d|kon(?:ta|ti)\s+(?:bhalo|valo|nibo))\b |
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

  def initialize(question, language:, session_state: nil)
    @normalized = question.to_s.unicode_normalize(:nfkc).tr(BANGLA_DIGITS, ASCII_DIGITS).downcase
    @language = language == 'mixed' ? 'bn' : language
    amounts = budget_amounts(@normalized)
    @budget_bdt = amounts.first if amounts.one? && !ambiguous_budget?(@normalized)
    @budget_unclear = @budget_bdt.nil? && (amounts.any? || BUDGET_CUE.match?(@normalized))
    inherit_budget(session_state) unless @budget_bdt || @budget_unclear
    @compared = {}
  end

  def budget_unclear?
    @budget_unclear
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
    RECOMMEND_INTENT.match?(@normalized) || @budget_bdt.present? || @budget_unclear
  end

  def price_reason_intent?
    PRICE_REASON_INTENT.match?(@normalized)
  end

  def eligible_fit?(item, record)
    return false if @budget_unclear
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

  def inherit_budget(session_state)
    return unless RECOMMEND_INTENT.match?(@normalized)

    budget = Plugent::Assistant::Agent::SessionBudget.sanitize(session_state.to_h.deep_stringify_keys['budget'])
    return unless budget

    @budget_bdt = BigDecimal(budget.fetch('amount_bdt').to_s)
    @inherited_budget = true
  end

  def ambiguous_budget?(text)
    AMBIGUOUS_BUDGET.match?(text) || FOREIGN_CURRENCY.match?(text)
  end

  def budget_amounts(text)
    shorthand = text.scan(K_BUDGET_PATTERN).map { |matches| BigDecimal(matches.compact.first) * 1000 }
    plain = text.scan(PLAIN_BUDGET_PATTERN).map { |matches| BigDecimal(matches.compact.first.delete(',')) }
    (shorthand + plain).uniq
  end

  def fit_reasons(item)
    parts = [localized(['available', 'stock-e ache', 'স্টকে আছে'])]
    if @budget_bdt
      cap = Plugent::Money.format(@budget_bdt).delete_suffix('.00')
      parts.unshift(budget_reason(cap))
    end
    material = item.dig(:custom_fields, 'material')
    parts << material if material.is_a?(String) && material.present?
    parts
  end

  def budget_reason(cap)
    return localized(["within your ৳#{cap} budget", "৳#{cap} budget-er moddhe", "৳#{cap} বাজেটের মধ্যে"]) unless @inherited_budget

    localized(["item price within ৳#{cap}; delivery and quantity not included",
               "Ek item-er dam ৳#{cap}-er moddhe; delivery ar poriman alada",
               "পণ্যের একক দাম ৳#{cap}-এর মধ্যে; ডেলিভারি ও মোট পরিমাণ এতে ধরা হয়নি"])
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
