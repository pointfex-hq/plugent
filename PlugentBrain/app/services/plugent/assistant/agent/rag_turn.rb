# frozen_string_literal: true

# Local opt-in reply mode (replyMode "rag" in live.json). The host reads the top published matches once,
# writes them into the prompt as compact text and makes a single model call without tools. The model's
# wording is shown as an unverified answer: it carries no sources, quote or cart change.
class Plugent::Assistant::Agent::RagTurn
  Contract = Plugent::Assistant::ProviderContract

  DEFAULT_TOP_K = 5
  # Seven search rows stay under the 4 KB tool result cap; ten rows exceed it and the read fails.
  MAX_SEARCH_ROWS = 7
  KNOWLEDGE_TOP_K = 3
  MAX_OUTPUT_TOKENS = 1024
  TEMPERATURE = 0.3
  HISTORY_MESSAGES = 6
  HISTORY_CHARS = 600
  KNOWLEDGE_CHARS = 400
  SUMMARY_CHARS = 160
  LOW_STOCK = 3

  # Buyer words that name who an item is for, matched as whole words after common Bangla endings are removed.
  RECIPIENTS = {
    men: %w[abbu abba baba father dad daddy papa bhai bhaiya brother husband swami jamai dada chele son boyfriend men mens gents
            বাবা আব্বু আব্বা ভাই ভাইয়া স্বামী জামাই দাদা ছেলে],
    women: %w[ammu amma ma mother mom mum bon apu sister wife bou stri meye daughter khala fupu nani dadi girlfriend women womens ladies
              মা মায়ের আম্মু আম্মা বোন আপু বউ স্ত্রী মেয়ে খালা নানি দাদি]
  }.transform_values(&:to_set).freeze
  WORD_ENDINGS = /(?:yer|der|er|ke|re|ra|r|য়ের|দের|ের|কে|র)\z/
  # A published field or category value that marks an item for one group only.
  ITEM_GROUP = {
    men: /\A(?:men|man|gents?|male|boys?|পুরুষ|ছেলে)(?:'?s)?\z/i,
    women: /\A(?:women|woman|ladies|lady|female|girls?|মহিলা|নারী|মেয়ে)(?:'?s)?\z/i
  }.freeze
  BUDGET_PATTERNS = [
    /(?:budget|bajet|বাজেট|under|below|within|max(?:imum)?|less than|up ?to)\s*(?:of\s*)?(?:tk\.?|taka|bdt|৳|টাকা)?\s*([\d০-৯][\d০-৯,]*)/i,
    /([\d০-৯][\d০-৯,]*)\s*(?:tk\.?|taka|bdt|৳|টাকা)?\s*(?:r|er|ar|এর|ের|র)?\s*(?:moddhe|modhe|moddhey|vitore|bhitore|niche|মধ্যে|ভিতরে|নিচে)/i
  ].freeze
  LANGUAGE_LINES = {
    'banglish' => 'The buyer writes Banglish. Reply in Banglish: Bangla words written in English letters. Do not use Bangla script.',
    'bn' => 'The buyer writes Bangla. Reply in Bangla script.',
    'mixed' => 'The buyer mixes Bangla and English. Reply the same way.',
    'en' => 'The buyer writes English. Reply in English.'
  }.freeze

  RULES = <<~TEXT
    You are the online sales assistant of this shop. Chat like a friendly, helpful salesperson.
    Reply in the buyer's language: Bangla, Banglish (Bangla written in English letters) or English.
    Use only the SHOP DATA message for products, prices, stock, sizes, colours, delivery and policies.
    Never invent a product, price, discount, delivery time or policy.
    When the buyer is browsing or wants a suggestion, recommend up to three fitting items with their price and one short reason each,
    then ask one short question that moves the sale on, such as size, colour, budget or who it is for.
    Match the person: a father, brother or husband needs men's or unisex items; a mother, sister or wife needs women's or unisex items. Ask if unsure.
    Keep every suggestion within the buyer's budget. Add prices together only when the buyer asks for a total.
    A short follow-up such as "XL ache?" refers to the items in your previous reply. If it could mean several items, ask which one.
    If the shop data does not answer the question, say you are not sure and suggest checking with the shop owner.
    For a total, multiply each price by its quantity, add the delivery fee for the buyer's area and show the sum.
    Keep replies under 120 words in plain text. Do not use markdown such as ** or #, and no tables.
  TEXT

  def self.mode
    ENV['PLUGENT_REPLY_MODE'] == 'rag' ? 'rag' : 'agent'
  end

  def self.top_k
    value = Integer(ENV.fetch('PLUGENT_RAG_TOP_K', DEFAULT_TOP_K.to_s), 10)
    value.clamp(1, MAX_SEARCH_ROWS)
  rescue ArgumentError, TypeError
    DEFAULT_TOP_K
  end

  # details: optional callable(context) returning { labels:, delivery: }, for tests.
  def initialize(tools:, limits:, clock:, top_k: DEFAULT_TOP_K, details: nil)
    @tools = tools
    @limits = limits
    @clock = clock
    @top_k = top_k
    @details = details
  end

  # Reads run through the same registry, trace and tool-call limit as model-requested reads.
  # Order by value so a low tool-call limit drops the category list first, then extra product details.
  def gather(context:, message:, history:, trace:)
    @context = context
    @trace = trace
    @hints = hints(message)
    rows = candidates(message, previous_question(history))
    entries = knowledge(message)
    products = pick(rows)
    { products: products, knowledge: entries, categories: categories, filters: @hints,
      **(@details ? @details.call(context) : shop_details) }
  end

  def messages(persona:, context:, language:, history:, message:, data:)
    shop = [RULES, "This shop is #{context.shop_name}."]
    shop << persona.prompt_section if persona.respond_to?(:prompt_section)
    [
      Contract.system_message(shop.join("\n")),
      *history_messages(history),
      Contract.system_message("#{LANGUAGE_LINES.fetch(language.to_s, "Reply in the buyer's language.")}\n#{data_text(data)}"),
      Contract.user_message(message.to_s.strip)
    ]
  end

  def payload(response, language, limit)
    text = response.content.to_s.strip
    fence = /\A\x60{3}[a-z]*[ \t]*\r?\n(.*?)\r?\n\x60{3}\z/im.match(text)
    text = fence[1].strip if fence
    # Test Chat and Messenger show plain text, so drop bold and heading marks.
    text = text.gsub(/\*\*(.+?)\*\*/m, '\\1').gsub(/__(.+?)__/m, '\\1').gsub(/^[ \t]*\#{1,6}[ \t]+/, '').strip
    return if text.empty?

    { outcome: 'answer', reason_code: 'rag_model_text', language: language, reply_text: text[0, limit], sources: [], observed: {} }
  end

  private

  def categories
    data = read('list_catalogue_overview', {})
    Array(data.is_a?(Hash) ? data[:categories] : nil).filter_map { |row| row.is_a?(Hash) ? row[:name] || row[:category] : row }.first(20)
  end

  # A short follow-up such as "eta koto?" also searches the previous question, with that question's
  # budget and recipient unless the new message names its own.
  def candidates(message, previous)
    rows = search(message)
    if rows.size < @top_k && previous.present?
      @hints = hints(previous).merge(@hints)
      rows = (rows + search(previous)).uniq { |row| row[:id] }
    end
    # "ammur jonno 1500 er moddhe" names no product: browse the published catalogue with the same filters.
    rows = search(nil, browse: true) if rows.empty? && @hints.any?
    rows
  end

  # Over-fetch when a recipient is named, because items for the other group are dropped after their details are read.
  def search(query, browse: false)
    return [] if query.blank? && !browse

    limit = [@hints[:for] ? @top_k + 2 : @top_k, MAX_SEARCH_ROWS].min
    arguments = { 'limit' => limit }
    arguments['query'] = query.to_s.strip[0, 120] unless browse
    arguments['max_price_bdt'] = @hints[:max_price_bdt] if @hints[:max_price_bdt]
    data = read('search_catalogue', arguments)
    rows = data.is_a?(Hash) ? data[:items] : data
    Array(rows).select { |row| row.is_a?(Hash) && row[:id].is_a?(Integer) }
  end

  # Reads details for the best rows. An item whose published fields mark it for the other group is skipped.
  # Without details a row is kept only when no recipient was named, because it cannot be checked.
  def pick(rows)
    kept = []
    rows.each do |row|
      break if kept.size >= @top_k

      item = (read('get_product_details', { 'item_id' => row[:id] }) || {})[:item]
      if item.nil?
        kept << row unless @hints[:for]
      elsif !other_group?(item)
        kept << item
      end
    end
    kept
  end

  def other_group?(item)
    return false unless @hints[:for]

    values = [item[:category], *Array(item[:custom_fields]&.values)].select { |value| value.is_a?(String) }.map(&:strip)
    other = @hints[:for] == :men ? :women : :men
    values.any? { |value| value.match?(ITEM_GROUP[other]) } && values.none? { |value| value.match?(ITEM_GROUP[@hints[:for]]) }
  end

  # Budget and recipient from the buyer's own words. Both groups named, or none, means no recipient filter.
  def hints(text)
    text = text.to_s.downcase
    words = text.scan(/[\p{L}\p{M}]+/).flat_map { |word| [word, word.sub(WORD_ENDINGS, '')] }
    groups = RECIPIENTS.select { |_group, set| words.any? { |word| set.include?(word) } }.keys
    budget = BUDGET_PATTERNS.lazy.filter_map { |pattern| pattern.match(text)&.[](1) }.first
    budget = Integer(budget.tr('০-৯', '0-9').delete(','), 10) if budget
    { for: groups.one? ? groups.first : nil, max_price_bdt: budget&.between?(1, 9_999_999) ? budget : nil }.compact
  end

  def knowledge(message)
    data = read('search_shop_knowledge', { 'query' => message.to_s.strip[0, 120], 'limit' => KNOWLEDGE_TOP_K })
    Array(data.is_a?(Hash) ? data[:entries] : data).select { |row| row.is_a?(Hash) }.first(KNOWLEDGE_TOP_K)
  end

  def read(name, arguments)
    return unless @tools.include?(name)
    return if @trace.tool_calls >= @limits.max_tool_calls || !@trace.remaining_seconds.positive?

    validation = @tools.validate(name, arguments)
    return unless validation.ok?

    @trace.ensure_current_claim!
    @trace.next_tool_call!
    started = @clock.call
    result = @tools.execute(name: name, arguments: validation.arguments, context: @context,
                            max_result_bytes: @limits.max_tool_result_bytes, time_budget: @trace.remaining_seconds)
    @trace.record_tool_result(tool: name, arguments: validation.arguments, result: result, started: started,
                              matches: result.dig(:internal_meta, :matches))
    deep_symbolize(result[:data]) if result[:ok]
  end

  # Published field labels and delivery fees, read with the same assistant access as the tools.
  def shop_details
    @context.with_read_access do |account|
      labels = Plugent::Facts.source::ShopField.where(account_id: account.id, publication: 'published')
                                               .to_h { |field| [field.storage_key, field.definition['label']] }
      { labels: labels, delivery: delivery_fees(account.id) }
    end
  rescue Plugent::AssistantContext::AccountUnavailable, ActiveRecord::ActiveRecordError, RuntimeError => e
    # Labels and fees are optional context. Log only the error class.
    Rails.logger.warn(JSON.generate(event: 'plugent_rag_shop_details_unavailable', error_class: e.class.name))
    { labels: {}, delivery: nil }
  end

  def delivery_fees(account_id)
    return unless Plugent::Assistant::DeliveryPolicyEligibility.unconditional_fee_allowed?(account_id: account_id)

    setting = Plugent::Facts.source::BusinessSetting.find_by(account_id: account_id)
    return unless setting&.delivery_configured?

    if setting.delivery_mode == 'flat'
      "#{money(setting.delivery_fee_bdt)} anywhere"
    else
      { 'inside Dhaka' => setting.delivery_fee_inside_dhaka_bdt, 'outside Dhaka' => setting.delivery_fee_outside_dhaka_bdt }
        .compact.map { |area, fee| "#{money(fee)} #{area}" }.join(', ')
    end
  end

  def data_text(data)
    lines = ['SHOP DATA']
    lines << "Categories: #{data[:categories].join(', ')}" if data[:categories].any?
    filters = data[:filters] || {}
    applied = [("for #{filters[:for]} or everyone" if filters[:for]), ("up to #{money(filters[:max_price_bdt])}" if filters[:max_price_bdt])].compact
    lines << "Products matching this question (#{applied.join(', ')}):" if applied.any?
    lines << 'Products matching this question:' if applied.empty?
    lines.concat(data[:products].any? ? data[:products].map { |item| product_line(item, data[:labels]) } : ['- none found'])
    if data[:knowledge].any?
      lines << 'Shop policies and answers:'
      lines.concat(data[:knowledge].map { |entry| knowledge_line(entry) })
    end
    lines << "Delivery fee: #{data[:delivery]}" if data[:delivery].present?
    lines.join("\n")
  end

  def product_line(item, labels)
    head = "- #{item[:name]}"
    head += " (SKU #{item[:sku]}" + (item[:category].present? ? ", #{item[:category]})" : ')') if item[:sku].present?
    price = item[:price_mode] == 'quote' ? 'price on request' : money(item[:price_bdt])
    parts = ["#{head}: #{price}"]
    parts << availability(item)
    fields = field_text(item[:custom_fields], labels || {})
    parts << fields if fields.present?
    summary = (item[:description] || item[:summary]).to_s.squish
    summary = "#{summary[0, SUMMARY_CHARS].sub(/\s+\S*\z/, '')}…" if summary.length > SUMMARY_CHARS
    parts << summary if summary.present?
    parts.compact.join('. ')
  end

  def availability(item)
    variants = Array(item[:variants]).select { |variant| variant.is_a?(Hash) }
    return stock_word(item[:stock_state], item[:stock]) if variants.empty?

    base = item[:price_bdt]
    available, sold_out = variants.partition { |variant| variant[:stock_state] == 'in_stock' || variant[:stock].to_i.positive? }
    text = []
    text << "Available: #{available.map { |variant| variant_label(variant, base) }.join(', ')}" if available.any?
    text << "Sold out: #{sold_out.map { |variant| variant_label(variant, base, stock: false) }.join(', ')}" if sold_out.any?
    text.join('. ')
  end

  def variant_label(variant, base, stock: true)
    label = Array(variant[:options]&.values).join(' ')
    price = variant[:effective_price_bdt] || variant[:price_bdt]
    label += " #{money(price)}" if price.present? && base.present? && BigDecimal(price.to_s) != BigDecimal(base.to_s)
    label += ' (only a few left)' if stock && variant[:stock].is_a?(Integer) && variant[:stock].between?(1, LOW_STOCK)
    label
  end

  def stock_word(state, count)
    return 'In stock (only a few left)' if state == 'in_stock' && count.is_a?(Integer) && count.between?(1, LOW_STOCK)

    { 'in_stock' => 'In stock', 'out_of_stock' => 'Sold out' }.fetch(state.to_s, 'Stock not recorded')
  end

  def field_text(fields, labels)
    return unless fields.is_a?(Hash)

    fields.filter_map do |key, value|
      next if key.to_s == 'assistant_aliases' || value.blank? || value.is_a?(Hash)

      label = labels[key.to_s] || key.to_s.tr('_', ' ').capitalize
      "#{label}: #{value}"
    end.join('; ').presence
  end

  def knowledge_line(entry)
    text = "- #{entry[:title]}: #{entry[:body].to_s[0, KNOWLEDGE_CHARS]}"
    text += " Conditions: #{entry[:conditions]}." if entry[:conditions].present?
    text += " Exceptions: #{entry[:exceptions]}." if entry[:exceptions].present?
    text += " Valid until #{entry[:expires_at].to_s[0, 10]}." if entry[:expires_at].present?
    text
  end

  def history_messages(history)
    Array(history).last(HISTORY_MESSAGES).filter_map do |entry|
      role, content = Plugent::Assistant::Agent::PromptBuilder.extract_history_entry(entry)
      next unless content.is_a?(String) && content.present?

      case role
      when 'user' then Contract.user_message(content[0, @limits.max_input_chars])
      when 'assistant' then Contract.assistant_message(content: content[0, HISTORY_CHARS])
      end
    end
  end

  def previous_question(history)
    Array(history).reverse_each do |entry|
      role, content = Plugent::Assistant::Agent::PromptBuilder.extract_history_entry(entry)
      return content if role == 'user' && content.is_a?(String) && content.present?
    end
    nil
  end

  def money(amount)
    return 'price not recorded' if amount.blank?

    number = BigDecimal(amount.to_s)
    "৳#{number.frac.zero? ? number.to_i : number.to_s('F')}"
  end

  def deep_symbolize(value)
    case value
    when Hash then value.to_h { |key, inner| [key.to_sym, deep_symbolize(inner)] }
    when Array then value.map { |inner| deep_symbolize(inner) }
    else value
    end
  end
end
