# frozen_string_literal: true

class Plugent::Assistant::Agent::EvidenceRechecker
  DELIVERY_FEE_FIELDS = %w[delivery_fee_bdt delivery_fee_inside_dhaka_bdt delivery_fee_outside_dhaka_bdt].freeze

  def valid?(context:, sources:, dependencies: nil)
    records = normalize_sources(sources)
    deps = normalize_dependencies(dependencies, records)
    return true if records.empty? && deps.empty?

    context.with_read_access { |account| valid_sources_and_deps?(account.id, records, deps) }
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # Hold a short shared lock through the Redis acceptance script. All source
  # triggers and the publisher take the exclusive counterpart before commit.
  def admit(context:, sources:, dependencies:)
    records = normalize_sources(sources)
    deps = normalize_dependencies(dependencies, records)
    context.with_read_access do |account|
      key = ApplicationRecord.connection.quote("plugent.publication/#{account.id}")
      ApplicationRecord.connection.execute("SELECT pg_advisory_xact_lock_shared(hashtextextended(#{key}, 0))")
      next false unless valid_sources_and_deps?(account.id, records, deps)

      yield
      true
    end
  end

  private

  def valid_sources_and_deps?(account_id, records, deps)
    grouped = records.group_by { |source| source[:kind] }
    grouped.all? { |kind, entries| valid_group?(account_id, kind, entries) } &&
      deps.all? { |dep| valid_dependency?(account_id, dep) }
  end

  def normalize_dependencies(dependencies, records)
    supplied = Array(dependencies).filter_map { |dep| dep.stringify_keys if dep.is_a?(Hash) }
    supplied + legacy_fee_dependencies(records).reject { |dependency| supplied.include?(dependency) }
  end

  def legacy_fee_dependencies(records)
    return [] unless records.any? { |source| delivery_fee_source?(source) }

    item_ids = records.filter_map { |source| source[:id] if source[:kind] == 'catalogue_item' }.uniq
    [{ 'kind' => 'delivery_policy_absent', 'item_ids' => item_ids }]
  end

  def delivery_fee_source?(source)
    source[:kind] == 'business_setting' && Array(source[:fields_used]).map(&:to_s).intersect?(DELIVERY_FEE_FIELDS)
  end

  def valid_dependency?(account_id, dep)
    case dep['kind']
    when 'delivery_policy_absent'
      Plugent::Assistant::DeliveryPolicyEligibility.unconditional_fee_allowed?(account_id: account_id, item_ids: dep['item_ids'])
    when 'cart_offer'
      return false unless Plugent::Money.valid?(dep['subtotal'])

      offer = Plugent::Assistant::CartOffer.current(account_id, BigDecimal(dep['subtotal']))
      offer.dig(:source, :id) == dep['id'] && !!offer[:unresolved] == dep['unresolved']
    when 'knowledge_window'
      dep['until'].is_a?(Numeric) && Time.current.to_f < dep['until']
    when 'publication_version'
      return false unless dep['version'].is_a?(Integer) && dep['version'] >= 0

      (Plugent::PublicationVersion.find_by(account_id: account_id)&.version || 0) == dep['version']
    else
      false
    end
  end

  def normalize_sources(sources)
    Array(sources).filter_map do |source|
      next unless source.is_a?(Hash)

      symbolized = source.symbolize_keys
      symbolized if symbolized[:kind].present?
    end
  end

  def valid_group?(account_id, kind, entries)
    case kind
    when 'catalogue_item' then valid_items?(account_id, entries)
    when 'variant' then valid_variants?(account_id, entries)
    when 'business_setting' then valid_settings?(account_id, entries)
    when 'faq' then valid_knowledge?(account_id, entries)
    else false
    end
  end

  def valid_items?(account_id, entries)
    rows = Plugent::Facts.source::CatalogueItem.where(account_id: account_id, status: 'visible', id: entries.pluck(:id)).index_by(&:id)
    revisions_match?(rows, entries)
  end

  def valid_variants?(account_id, entries)
    variants = Plugent::Facts.source::CatalogueVariant.where(account_id: account_id, id: entries.pluck(:id)).index_by(&:id)
    return false unless revisions_match?(variants, entries)

    item_ids = variants.values.map(&:catalogue_item_id).uniq
    visible_count = Plugent::Facts.source::CatalogueItem.where(account_id: account_id, status: 'visible', id: item_ids).count
    visible_count == item_ids.size
  end

  def valid_settings?(account_id, entries)
    setting = Plugent::Facts.source::BusinessSetting.find_by(account_id: account_id)
    setting.present? && entries.all? { |entry| setting.id == entry[:id] && setting.revision == entry[:revision] }
  end

  def valid_knowledge?(account_id, entries)
    source = Plugent::Facts.source
    items = source::CatalogueItem.visible_to_assistant(account_id).select(:id)
    variants = Plugent::KnowledgeScope.current(source::KnowledgeEntry.where(account_id: account_id, catalogue_item_id: items), variant_id: :any)
    rows = source::KnowledgeEntry.eligible_for_assistant(account_id).or(variants).where(id: entries.pluck(:id)).index_by(&:id)
    return false if rows.values.any? do |row|
      !Plugent::Assistant::CartOffer.valid?(row) &&
        self.class.protected_claim?([row.title, row.body].join(' '))
    end

    revisions_match?(rows, entries)
  end

  def revisions_match?(rows, entries)
    entries.all? do |entry|
      record = rows[entry[:id]]
      record.present? && record.revision == entry[:revision]
    end
  end

  # For replay of older FAQ references only. Never apply this to model wording.
  FULFILLMENT_ACTION = /
    \b(?:packages?|deliver(?:s|ed|ing|y)?|ships?|shipped|shipping|dispatch(?:es|ed|ing)?|
         arrive(?:s|d|ing)?|reach(?:es|ed|ing)?|drop(?:s|ped|ping)?\s+off|send(?:s|ing)?\s+out|
         sent\s+out|hand(?:s|ed|ing)?\s+over|on\s+(?:its|the)\s+way|
         get\s+(?:it|this|that)\s+to\s+you|
         (?:you(?:'ll|\s+will)|it(?:'ll|\s+will|\s+gets?))\s+(?:get|receive|have|reach)\s+(?:it|this|that|them|to\s+you))\b|
    (?:পৌঁছাবে|পৌঁছে\s+যাবে|হাতে\s+পাবেন|পাঠিয়ে\s+দেব|পাঠিয়ে\s+দেব|পাঠানো\s+হবে)|
    \b(?:pouchabe|pouchay|pathabo|hate\s+paben)\b
  /ix
  FULFILLMENT_CUE = /
    \b(?:tomorrow|today|tonight|next\s+(?:day|morning|evening|afternoon)|same[-\s]?day|overnight|
         express|within\s+\d|in\s+\d+\s+(?:hours?|days?|mins?|minutes?)|\d+[-\s]?(?:hour|day)|
         doorstep|door|home|address|dhaka|nationwide|countrywide|worldwide|your|to\s+you|
         parcel|package|order|courier|box|free|complimentary|fee|charge|cost)\b|
    (?:আগামীকাল|কালকে|কাল|আজকে|আজ|ঘণ্টা|ঘন্টা|দিনে|দিন|বাসায়|বাসায়|হাতে|ঠিকানায়|ঠিকানায়)|
    \b(?:kal|kalke|ajke|ghonta|dine|basay|hate)\b
  /ix

  STOCK_EXPLICIT = /
    \b(?:(?:in|out\s+of|low|limited|plenty\s+of|back\s+in|left\s+in|fresh)\s+stock|
         stock\s+(?:is|are|available|limited|low|left|remaining|ready|running|ache|ase|nei|nai|shesh|kom)|
         restock\w*|sold\s+out|sells?\s+out|selling\s+fast|inventory|on\s+hand|
         only\s+(?:a\s+few|\d+|one|two|three|four|five)\s+(?:left|remaining|available)|
         \d+\s+(?:left|available|remaining|pieces?|pcs|units?))\b|
    (?<![\p{L}\p{M}])স্টক(?:টা|টি|ের|ে)?(?![\p{L}\p{M}])
  /ix
  SIZE_COVERAGE = /
    \b(?:every|all|any|each|full)(?:\s+(?:single|possible))?\s+(?:sizes?|colours?|colors?|variants?|shades?)\b|
    \bsizes?\s+(?:xs|s|m|l|xl|xxl)\b|
    \b(?:xs|s|m|l|xl|xxl)\s*(?:to|through|[-–—]|,|and|or)\s*(?:xs|s|m|l|xl|xxl)\b|
    \b(?:extra[-\s]?small|small|medium|large|extra[-\s]?large)\s*(?:to|through|[-–—]|,|\s+(?:and|or))\s*
    (?:extra[-\s]?small|small|medium|large|extra[-\s]?large)\b|
    (?:সব|যেকোনো|প্রতিটি|সবগুলো)\s*(?:সাইজ|রঙ|কালার)|
    (?:পাওয়া\s+(?:যায়|যাবে|যাচ্ছে)|পাওয়া\s+(?:যায়|যাবে|যাচ্ছে)|রেডি\s+আছে)|
    \b(?:sob|jekono|all)\s*(?:size|color|colour)\w*\b|
    \b(?:pawa\s+(?:jay|jabe|jacche)|ready\s+ache)\b
  /ix
  AVAILABILITY_VERB = /\b(?:available|ready|carried|stocked|offered|comes?\s+in|up\s+for\s+grabs|grab\s+it|get\s+it|pick\s+it)\b/i
  AVAILABILITY_CUE = /
    \b(?:sizes?|colours?|colors?|variants?|items?|products?|pieces?|xs|xl|xxl|
         now|today|right\s+now|here|online|stock|order|purchase|delivery|pickup)\b
  /ix

  PRICING_EXPLICIT = /
    [৳$€£]|\d+\s*%|\b(?:bdt|taka|tk|usd|eur|gbp|bucks|dollars?|euros?|pounds?|rupees?)\b|
    \b(?:prices?|priced|pricing|discounts?|discounted|promos?|promotions?|coupons?|vouchers?|
         clearance|markdowns?|deals?|on\s+sale|half\s+(?:off|price)|buy\s+\d+\s+get\s+\d+|
         (?:save|take|get)\s+(?:\d+|৳|\$|half|extra)|\d+\s+off|
         (?:flash|mega|eid|winter|summer|holiday|weekend|today'?s?|special|limited|exclusive)\s+
         (?:sales?|offers?|deals?|prices?|pricing))\b|
    (?<![\p{L}\p{M}])(?:(?:টাকা|দাম|মূল্য|চার্জ|ফি|ছাড়|ছাড়|ডিসকাউন্ট|অফার|বিনামূল্যে)(?:টা|টি|গুলো|ের|র|ে)?|
       ফ্রি\s*(?:ডেলিভারি|শিপিং|গিফট|রিটার্ন))(?![\p{L}\p{M}])|
    \b(?:daam|dam\s*(?:koto|holo|hobe|\d|kom|beshi))\b
  /ix
  FEE_WORD = /\b(?:costs?|costing|worth|charges?|charged|charging|fees?|pay|paid|paying|payment)\b/i
  FEE_CUE = /
    (?:\d|৳|\$|€|£|\b(?:nothing|zero|extra|no|free|complimentary|tk|bdt|taka|
                        ship\w*|deliver\w*|return\w*|exchange\w*|order\w*|item|product|you|us|it)\b)
  /ix
  FREE_WORD = /\b(?:free|complimentary|waived|zero\s+(?:cost|fee|charge)|no\s+(?:extra\s+)?(?:cost|fee|charge)|for\s+free)\b/i
  FREE_CUE = /
    \b(?:for\s+free|delivery|shipping|ship|return\w*|exchange\w*|gift|sample|pickup|replacement|
         trial|today|now|over|above|with|order|purchase|item|product|to\s+(?:deliver|ship|send|bring))\b
  /ix

  def self.protected_claim?(text)
    normalized = text.to_s.unicode_normalize(:nfkc).tr('০১২৩৪৫৬৭৮৯', '0-9')
    pricing_or_promo_claim?(normalized) || availability_claim?(normalized) ||
      (FULFILLMENT_ACTION.match?(normalized) && FULFILLMENT_CUE.match?(normalized)) ||
      /\b(?:order|payment)\s+(?:is\s+)?(?:confirmed|received|paid|dispatched|cancelled|shipped|delivered)\b/i.match?(normalized)
  end

  def self.availability_claim?(text)
    STOCK_EXPLICIT.match?(text) ||
      SIZE_COVERAGE.match?(text) ||
      (AVAILABILITY_VERB.match?(text) && AVAILABILITY_CUE.match?(text))
  end

  def self.pricing_or_promo_claim?(text)
    PRICING_EXPLICIT.match?(text) ||
      (FEE_WORD.match?(text) && FEE_CUE.match?(text)) ||
      (FREE_WORD.match?(text) && FREE_CUE.match?(text))
  end

  private_class_method :availability_claim?, :pricing_or_promo_claim?
end
