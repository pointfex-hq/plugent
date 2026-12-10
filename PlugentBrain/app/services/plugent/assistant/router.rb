# frozen_string_literal: true

module Plugent::Assistant
  class Router
    SPELLINGS = { 'kto' => 'koto', 'koito' => 'koto', 'daam' => 'dam', 'paowa' => 'pawa',
                  'plz' => 'please', 'pls' => 'please', 'dhk' => 'dhaka', 'delivry' => 'delivery',
                  'delivary' => 'delivery', 'hv' => 'have' }.freeze
    SKU = /(?<![\p{Alnum}-])(?:(?=[a-z0-9-]*\d)[a-z][a-z0-9]*(?:-[a-z0-9]+)+|(?:hidden|secret)-[a-z0-9]+)(?![\p{Alnum}-])/i
    ATTACHED_PARTICLE = /(?<=[a-z0-9])-?(?:গুলোর|গুলো|টার|টির|য়ের|য়ের|তে|এর|টা|টি|এ|ও)(?![\p{L}\p{M}])/i
    CORRECTION = /\A(?:actually|instead|rather|no|na|না|আসলে)\b[\s,·]+|(?:\b(?:not|noy)\b|নয়|নয়)[\s,·]+/i
    FAQ = {
      /open(?:ing)?|hours|closing|friday|খোলা|খোলেন|bondho|kholen|khole|খোলে/i => 'opening',
      /\bcod\b|cash on delivery|ক্যাশ অন ডেলিভারি|payment method|\b(?:advance (?:payment|dite)|pay in advance)\b/i => 'payment',
      /exchange|\breturn\b|\brefund\s+policy\b|রিফান্ড\s+নীতি|বদল|ফেরত নেন|চেঞ্জ করা/i => 'return',
      /first.time.*discount|discount.*first.time/i => 'discount',
      /\bwarrant(?:y|ies)\b|ওয়ারেন্টি|ওয়ারেন্টি|গ্যারান্টি/i => 'warranty',
      /\b(?:repair|installation|technician)\b.{0,35}\b(?:coverage|service area)\b|(?:মেরামত|সার্ভিস).{0,30}(?:কোন এলাকা|কোন এলাকায়)/i => 'service coverage'
    }.freeze
    DELIVERY = /\b(?:deliver\w*|ship\w*|courier|parcel|send|fee|charge|patha(?:bo|ben|te|no))\b|ডেলিভারি|ডেলিভারী|চার্জ|পাঠা(?:তে|বেন|বো)|কুরিয়ার|কুরিয়ার/i
    DELIVERY_DETAILS = /\b(?:deliver\w*|ship\w*|courier|parcel)\b|ডেলিভারি|ডেলিভারী|কুরিয়ার|কুরিয়ার/i
    STOCK = /\b(?:stock|available|ache|ase|asen|pa(?:o)?wa|pabo|paben|hobe)\b|\bhow many\b|\bleft\b|আছে|পাওয়া|পাওয়া|স্টক|do you have/i
    PRICE = /\bprice\b|how much|\b(?:dam|daam|koto|taka|tk)\b|দাম|মূল্য|কত/i
    GENERIC_FACT = /\A(?:price|stock|availability|how many(?: left)?|how much|(?:and\s+)?(?:dam|stock)\s+koto|দাম(?: কত)?|স্টক(?: কত| আছে)?)\s*\z/i
    PRODUCT_FACTS = %w[price stock].freeze
    COMPOUND_FACTS = %w[price stock delivery delivery_eta faq budget].freeze
    VISIT_FEE = /\b(?:visit|call.out|on.site|technician)\s+(?:fee|charge|cost)\b|(?:ভিজিট|বাসায় আসার|বাসায় আসার).{0,18}(?:খরচ|ফি|চার্জ)/i
    REPAIR_QUOTE = /
      \b(?:repair|fix(?:ing)?|servicing)\b.{0,32}\b(?:quote|estimate|cost|price|charge|khoroch|dam|koto)\b |
      \b(?:quote|estimate|cost|price|charge|khoroch|dam|koto)\b.{0,32}\b(?:repair|fix|servicing)\b |
      (?:মেরামত|ঠিক করতে|সারাতে).{0,24}(?:খরচ|কত টাকা|চার্জ|ফি|দাম)
    /ix
    BANGLA_BOOKING = /
      (?<![\p{L}\p{M}])(?:বুক(?:িং)?|(?:অ্যা|এ)প(?:য়|য়)েন্টমেন্ট|স্লট|সিরি(?:য়|য়)াল).{0,38}
        (?:কর(?:তে|বেন|ে দিন)|রাখ(?:তে|বেন|ুন)|নিতে|দিতে|পাব|দিন|দেবেন|বদল|বাতিল|সরি(?:য়|য়)ে) |
      (?:মেরামত|সারা(?:তে|নোর)|সার্ভিস|ভিজিট|মিস্ত্রি|টেকনিশি(?:য়|য়)ান).{0,48}
        (?:সম(?:য়|য়)|তারিখ)(?:টা|টি)?\s*(?:ঠিক|বদল|পাল্টে) |
      (?:মেরামত|সার্ভিস|ভিজিট).{0,30}(?:বুকিং|স্লট|সিরি(?:য়|য়)াল)(?:টা|টি)?\s*(?:চাই|হবে|আছে)
    /ix
    SERVICE_APPOINTMENT = /\b(?:send|arrange)\b.{0,35}\b(?:technician|repair person)\b|\b(?:technician|mistri|mekanik)\b.{0,30}\b(?:pathaben|pathate parben|ash\s*te parbe)\b|(?:টেকনিশি[য়য়]ান|মিস্ত্রি).{0,30}(?:পাঠাবেন|পাঠাতে পারবেন|আসতে পারবে)/i
    DELIVERY_ETA = /\b(?:arrive|arrival|delivery time|when will it get here|delivery kotodin)\b|(?:কবে|কখন)\s+(?:পৌঁছ|পাব)|(?:ডেলিভারি|পার্সেল).{0,18}(?:কতদিন|কবে পৌঁছ)/i
    DELIVERY_FEE_FOLLOW_UP = /
      \A(?:(?:and|ar|আর)\s+)?(?:(?:only|just|shudhu|শুধু)\s+)?(?:
        (?:(?:what(?:'s|\s+is)|how\s+much(?:\s+is)?)\s+)?(?:the\s+)?(?:delivery|shipping|courier)(?:\s+(?:fee|charge|cost))?(?:\s+(?:again|abar|koto|bolben|কত)){0,3} |
        how\s+much\s+for\s+(?:delivery|shipping|courier) |
        (?:ডেলিভারি|ডেলিভারী|কুরিয়ার|কুরিয়ার)\s*(?:ফি|চার্জ|খরচ)?\s*(?:কত(?:\s+টাকা)?)?
      )[\s.·]*\z
    /ix
    DELIVERY_DURATION_FOLLOW_UP = /\A(?:how many days|how long(?: will it take)?)\s*[.]?\z/i
    AD_REFERENCE = /\b(?:ads?|advertisement|story)\b|বিজ্ঞাপন|স্টোরি/i
    OFFER = /\b(?:offers?|promotions?|deals?)\b|অফার/i
    VARIANT = /\b(?:size\s+(xs|s|m|l|xl|xxl)|(xs|s|m|l|xl|xxl)\s+size|(xs|xl|xxl))\b/i
    SIZE_NAMES = { 'এক্সএল' => 'xl', 'এম' => 'm', 'এস' => 's', 'এল' => 'l' }.freeze
    COLORS = /\b(?:black|white|navy|red|blue)\b|কালো|সাদা|লাল|নীল/i
    COLOR_NAMES = { 'কালো' => 'black', 'সাদা' => 'white', 'লাল' => 'red', 'নীল' => 'blue' }.freeze
    FIND = /\b(?:find|show|dekhan|dekhen|dekhate|looking for|khuj\w*)\b|দেখান|খুঁজ|লুকানো পণ্য|অন্য দোকানের পণ্য|\bkache\s+[\p{L}\p{M}]+\s+ache/i
    COMPARE = /compare|difference between|which (?:one|is) better|which one is better|তুলনা|দ্বিতী[য়য়]টা|দুটোর মধ্যে|প্রথম.{0,40}মধ্যে|kont[ae] better/i
    PRIOR_PAIR = /\b(?:those|these|the) two\b|\bboth\b|দুটো|দুটার|দুটির/i
    CHEAPER = /cheaper|less expensive|কম দামের|সস্তা|kom dam|shosta/i
    BUDGET = /(?:budget|under|below|within|up to|সর্বোচ্চ|বাজেট|মধ্যে|moddhe|er niche)/i
    LIMIT_AMOUNT = /(?<![\d.])([0-9]{1,10}(?:\.[0-9]{1,2})?)(?![\d.]|,\d)/
    CATEGORY = {
      /\bshirt(?:s)?\b|শার্ট/i => 'shirts', /\bheadphones?\b|হেডফোন/i => 'headphones',
      /\bblenders?\b|ব্লেন্ডার/i => 'blenders', /\bjackets?\b|জ্যাকেট/i => 'jackets',
      /\bcoats?\b|কোট/i => 'coats'
    }.freeze
    EARLY_ROUTES = {
      /\A(?:hi|hello|hey|u there|anyone)(?:[ ·]+(?:hi|hello|hey|anyone))*[ ·.]*\z/i => 'greeting',
      /\[photo:|\bsticker\b|স্টিকার|location pin|লোকেশন পিন/i => 'media',
      /\[voice note:|voice note|ভয়েস নোট/i => 'voice',
      BANGLA_BOOKING => 'human',
      VISIT_FEE => 'visit_fee',
      REPAIR_QUOTE => 'repair_quote',
      SERVICE_APPOINTMENT => 'human',
      /\b(?:booking|book korechilam|appointment)\b|(?:fridge|refrigerator).{0,50}(?:leak|pani por)|ফোন.{0,20}ঠিক হয়েছে|urgent.{0,25}service|50% off.{0,30}review|discount.{0,35}(?:dile|nibo)|appointment|i.d like to book|কাজ একসাথে করালে|আমার ফোনটা কই/i => 'human',
      /\border\s+(?:id|number|reference)\b|অর্ডার\s*(?:আইডি|নম্বর)/i => 'order_lookup',
      /order status|where.{0,20}(?:my|the) (?:order|parcel)|(?:অর্ডার|পার্সেল).{0,14}(?:কোথায়|কোথায়|কখন)/i => 'order_status',
      /complete address|পূর্ণ ঠিকানা|address complete|ঠিকানা.{0,30}(?:হবে|যথেষ্ট)|(?:mirpur|মিরপুর).{0,25}(?:address|ঠিকানা)/i => 'address',
      /referral|story|স্টোরি|\bconfirm\b|\Ayes please do it[ ·.]*\z|\A(?:হ্যাঁ|হ্যা)[?.!\s]*\z/i => 'clarify_product'
    }.freeze

    def language_for(message)
      text = message.is_a?(String) && message.valid_encoding? ? message : ''
      return mixed?(text) ? 'mixed' : 'bn' if text.match?(/[\u0985-\u09B9]/)
      return 'banglish' if text.match?(/\b(?:koto|koyta|ki|ache|ase|amader|apnader|koren|hobe|kharap|bhai|kisu|eta|oita|ei|dam|taka|moddhe|ta|tora|kal|bikel|lagbe|kivabe|kom|dekh|porbe|paowa|pawa|pabo|jabe|pathate|pathabo)\b/i)

      'en'
    end

    def call(message, context: {})
      text = normalize(message)
      normalized = text.gsub('শার্ট-', 'shirt-')
      sku = normalized[SKU]
      corrected = text.split(CORRECTION).last.to_s.strip if CORRECTION.match?(text)
      item = context[:item_id] if context[:trusted_item] || referential?(text) || variant_follow_up?(text, corrected)
      return { intent: 'clarify_product' } if !item && !sku && AD_REFERENCE.match?(text) && OFFER.match?(text)

      if !context[:single_intent] && !text.match?(/চেঞ্জ করা.{0,30}(?:দিনের মধ্যে|দিনের ভেতর)/i) && (parts = compound_routes(text, context))
        return { intent: 'compound', parts: parts }
      end
      issue = EARLY_ROUTES.find { |pattern, _value| pattern.match?(text) }&.last
      issue = nil if issue == 'clarify_product' && item && text.match?(/story|\bad\b|স্টোরি|বিজ্ঞাপন/i)
      if %w[visit_fee repair_quote].include?(issue) && sku
        return { intent: issue, query: sku }
      end
      return { intent: issue, lexical: text } if issue == 'repair_quote'
      return { intent: issue } if issue
      return { intent: 'delivery_eta' } if DELIVERY_ETA.match?(text)
      return { intent: 'delivery', zone_alias: mapped_area(text) } if text.match?(/service (?:area|dao)|service.{0,25}(?:jabe|coverage)/i)
      if text.match?(/bikash|bkash|nagad/i) && text.match?(/can i pay|how (?:do|can) i pay|advance/i)
        return { intent: 'faq', query: 'payment_terms' }
      end
      if text.match?(/\b(?:material|leather|reviews?|durability)\b|রিভিউ|ভালো টিকে/i) && item
        return { intent: 'recorded_attribute', item_id: item }
      end
      if text.match?(/কোনটা সস্তা|\bwhich.{0,20}cheaper/i) && normalized.scan(SKU).uniq.size == 2
        return { intent: 'compare', codes: normalized.scan(SKU).uniq }
      end
      if text.match?(/কয়দিনের মধ্যে|কয়দিনের মধ্যে|how many days.{0,25}(?:return|exchange)|(?:return|exchange).{0,25}how many days/i) && FAQ.keys.first(3).last.match?(text)
        return { intent: 'faq', query: 'return', policy_window: true }
      end
      sales = sales_route(normalized, context, sku)
      return sales if sales

      faq = FAQ.find { |pattern, _topic| pattern.match?(text) }&.last
      if DELIVERY.match?(text) && (!sku || !text.match?(/\bcharge\s+for\b/) || DELIVERY_DETAILS.match?(text))
        area = mapped_area(text, remembered: context[:remembered_area]) || context[:verified_area]
        return { intent: 'delivery', zone_alias: area } if area || !faq
      end
      if (context[:pending_delivery_area] || (corrected && context[:remembered_area])) && !sku && !faq
        area = mapped_area(corrected || text)
        return { intent: 'delivery', zone_alias: area } if area
      end
      if faq
        return { intent: 'faq', query: faq, item_id: sku ? nil : item, scope_sku: sku,
                 current_hours: faq == 'opening' && text.match?(/open now|still open|currently open|আজকে|আজ |এখন|খোলা আছে/i) }
      end

      option_text = corrected.presence || text
      size = option_text.match(VARIANT)&.captures&.compact&.first
      bangla_size = option_text.match(/সাইজ\s*(এক্সএল|এম|এস|এল)|(এক্সএল|এম|এস|এল)\s*সাইজ/)&.captures&.compact&.first
      size ||= SIZE_NAMES[bangla_size]
      size ||= option_text[/\A(?:size\s+)?(xs|s|m|l|xl|xxl)\b/, 1] if corrected && item
      size ||= text[/\bin\s+(xs|s|m|l|xl|xxl)\b/, 1] if sku
      size ||= text[/\b(xs|s|m|l|xl|xxl)\b(?=\s+(?:ase|ache|have|paben|pabo|pawa|available))/i] if STOCK.match?(text)
      color = option_text[COLORS]
      color = COLOR_NAMES.fetch(color, color)
      explicitly_priced = (sku && text.match?(/\bcharge\s+for\b/)) || PRICE.match?(text) && text.match?(/\b(?:price|how much|dam|daam)\b|দাম|মূল্য/i)
      stock = STOCK.match?(text) || (item && (size || color))
      intent = if explicitly_priced then 'price'
               elsif stock then 'stock'
               elsif PRICE.match?(text) || sku then 'price'
               else 'lookup'
               end
      named_lookup = FIND.match?(text)
      category = matching_category(text)
      if named_lookup && !sku && category && !explicitly_priced
        return {
          intent: 'category_search', lexical: text, category: category, color: PhotoColourHint.from_caption(text)
        }
      end

      # A colour in a saved name is resolved from the record before applying variant filters.
      { intent: intent, query: sku, item_id: sku ? nil : item, lexical: sku || item ? nil : text,
        named_lookup: named_lookup, category: category, variant_options: { size: size, color: color }.compact }
    end

    def normalize(message)
      message.unicode_normalize(:nfkc).downcase.tr('০১২৩৪৫৬৭৮৯', '0-9')
             .gsub(ATTACHED_PARTICLE, ' ')
             .gsub(Regexp.union(SKU, /\b(?:#{Regexp.union(SPELLINGS.keys).source})\b/)) { |term| SPELLINGS.fetch(term, term) }
             .gsub(/\bpolo(?:\s+er|(?=\s+(?:black|white|navy)))(?!\s+shirt)/, 'polo shirt')
             .gsub(/[\p{So}&&[^৳]]/, ' ').gsub(/[!?;]+/, ' · ').squish
    end

    private

    def referential?(text)
      text.match?(/\b(?:this|that one|it|eta|oita|eita|ager ta)\b|এইটা|এটা|ওটা|এটির|ওটির|ওইটার|ওই\s|আগেরটা/) ||
        text.match?(/\A(?:black|white|navy|red|blue|কালো|সাদা|লাল|নীল)?\s*(?:ase|ache|pabo|paben|আছে)\s*[·.]?\z/)
    end

    def variant_follow_up?(text, corrected)
      if corrected
        return VARIANT.match?(corrected) || COLORS.match?(corrected) || corrected.match?(/\A(?:xs|s|m|l|xl|xxl)\b/)
      end

      text.match?(/\A(?:what about|how about|and|ar|আর)\s+(?:in\s+)?/) && (VARIANT.match?(text) || COLORS.match?(text))
    end

    def compound_routes(text, context)
      clauses = text.split(/\s*(?:·|,(?!\d))\s*|\s+(?:and|ar|আর|এবং|n)\s+/).reject(&:empty?)
      return if clauses.size < 2 || clauses.size > 4
      return if COMPARE.match?(text) || CHEAPER.match?(text) || EARLY_ROUTES.any? { |pattern, _| pattern.match?(text) }

      if BUDGET.match?(text)
        budgets = clauses.map { |clause| sales_route(clause, {}, nil) }
        complete_budgets = budgets.select { |route| route&.fetch(:intent) == 'budget' && route[:limit] && route[:category] }
        return complete_budgets if complete_budgets.size == clauses.size && complete_budgets.map { |route| route[:category] }.uniq.size == clauses.size
        # A price ceiling and a category can describe the same request across a comma.
        if complete_budgets.empty?
          whole_budget = sales_route(text, {}, nil)
          return if whole_budget[:limit] && whole_budget[:category]
        end
      end
      scoped = context.merge(single_intent: true)
      routes = clauses.map { |clause| call(clause, context: scoped) }
      if routes.any? { |route| route[:intent] == 'delivery' }
        routes = clauses.zip(routes).map do |clause, route|
          DELIVERY_DURATION_FOLLOW_UP.match?(clause) ? { intent: 'delivery_eta' } : route
        end
      end
      return if routes.uniq.one? && routes.first[:intent] == 'faq'
      if routes.all? { |route| route[:intent] == 'delivery' }
        areas = routes.filter_map { |route| route[:zone_alias] }.uniq
        return if areas.empty? || (areas.one? && !context[:verified_area])
      end

      return unless routes.count { |route| COMPOUND_FACTS.include?(route[:intent]) } >= 2

      product = routes.find do |route|
        PRODUCT_FACTS.include?(route[:intent]) &&
          (route[:query] || route[:item_id] || (route[:lexical].present? && !GENERIC_FACT.match?(route[:lexical])))
      end
      routes.reject { |route| route[:intent] == 'lookup' }.map do |route|
        if product && PRODUCT_FACTS.include?(route[:intent]) && !route[:query] && GENERIC_FACT.match?(route[:lexical].to_s)
          product.merge(intent: route[:intent])
        else
          route
        end
      end
    end


    def sales_route(text, context, sku)
      if COMPARE.match?(text)
        codes = text.scan(SKU).uniq
        return { intent: 'compare', codes: codes, item_ids: context[:item_ids], lexical: text }
      end
      if CHEAPER.match?(text)
        return { intent: 'cheaper', query: sku, item_id: sku ? nil : context[:item_id], lexical: text }
      end
      return unless BUDGET.match?(text)

      text = text.gsub(/(?<![\p{Alnum}.-])(\d{1,6}(?:\.\d{1,2})?)k\b/) { (BigDecimal(Regexp.last_match(1)) * 1000).to_s('F').delete_suffix('.0') }
      # Remove grouping only for valid three-digit groups. Multiple amounts remain ambiguous.
      amounts = text.gsub(/(?<=\d),(?=\d{3}(?:\D|\z))/, '').scan(LIMIT_AMOUNT).flatten.uniq
      limit = amounts.one? ? BigDecimal(amounts.first) : nil
      category = matching_category(text)
      { intent: 'budget', limit: limit, category: category }
    end

    def matching_category(text)
      matches = CATEGORY.filter_map { |pattern, category| category if pattern.match?(text) }
      matches.first if matches.one?
    end

    def mixed?(text)
      text.scan(/[a-z]{2,}/i).any?
    end

    def mapped_area(text, remembered: nil)
      entries = JSON.parse(Rails.root.join('config/plugent_delivery_zones.json').read).fetch('entries')
      hits = entries.filter_map do |entry|
        entry.fetch('aliases').find do |name|
          text.match?(/(?<![\p{L}\p{M}\p{N}])#{Regexp.escape(name.unicode_normalize(:nfkc).downcase)}(?:তে|এর|ে|এ)?(?![\p{L}\p{M}\p{N}])/)
        end
      end
      return hits.first if hits.one?

      remembered if hits.empty? && DELIVERY_FEE_FOLLOW_UP.match?(text)
    end
  end
end
