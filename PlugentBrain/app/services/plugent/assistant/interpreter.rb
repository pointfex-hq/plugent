# frozen_string_literal: true

class Plugent::Assistant::Interpreter
  Action = Data.define(:type, :fields)

  MAX_ACTIONS = 4
  MAX_TEXT = 2000
  MAX_ID = (2**63) - 1
  LANGUAGES = %w[bn banglish en mixed].freeze
  HANDOFF_EVENTS = %w[payment_proof refund complaint human_request].freeze

  HUMAN_REQUEST = /
    \b(?:connect|transfer|put)\s+me\s+(?:through\s+)?(?:to|with)\b.*?\b(?:human|person|agent|staff|manager)\b |
    \b(?:talk|speak|chat)\s+(?:to|with)\s+(?:an?\s+|the\s+)?(?:real\s+)?(?:human|person|agent|manager|someone\s+real|staff\s+member)\b |
    \b(?:talk|speak|chat)\s+(?:to|with)\s+(?:(?:one\s+of\s+)?(?:your|the|an?)\s+)?(?:shop\s+|customer\s+service\s+|support\s+)?
      (?:representatives?|operators?|team|staff)\b |
    \b(?:get|put)\s+me\s+(?:through\s+)?(?:to|in\s+touch\s+with)\s+(?:your\s+|an?\s+|the\s+)?(?:support|staff|representative|operator)\b |
    \b(?:want|need)\s+(?:an?\s+)?(?:human|real\s+person|staff\s+member)\b |
    \b(?:human|real\s+person)\s+please\b |
    \b(?:kono\s+)?staff\s+(?:ase|ache|asen)\b |
    \b(?:call\s+(?:dao|den|diben|koren)|bot\s+na[,\s]+manush|manush(?:er)?\s+(?:sathe|diye))\b |
    (?:মানুষ|কর্মী|স্টাফ|ম্যানেজার)(?:ের|র)?\s*(?:সাথে|সঙ্গে)?\s*কথা\s*(?:বলতে|বলান|বলাই) |
    (?:একজন\s+)?(?:মানুষ|কর্মী|স্টাফ)(?:কে)?\s*(?:দিন|ডাকুন|দেন|দিয়ে\s+কথা) |
    (?:কল|ফোন)\s*(?:দিন|দেন|করবেন)
  /ix
  PAYMENT_PROOF = /\b(?:trx|txn)\b|(?:trx|txn|transaction)(?:[\s_-]*(?:id|ref|no\b|number|code)|\s*[:=\#])|
    payment\s+(?:proof|screenshot|receipt|ref|successful|confirmed|sent)|paid\s+(?:via|already)|\bi\s+(?:have\s+)?paid\b|
    পেমেন্ট\s*(?:করেছি|হয়েছে)|ট্রানজেকশন|টাকা\ পাঠি[য়য়]েছি|tk\ pathaisi|taka\ pathaisi/ix

  PAYMENT = /#{PAYMENT_PROOF}|বিকাশ|নগদ|bkash|nagad/i

  PRODUCT_FIELDS = %i[query item_id lexical named_lookup category variant_options].freeze
  VARIANT_OPTIONS = %i[size color].freeze
  BOOLEAN_FIELD = ->(value) { [true, false].include?(value) }
  FIELD_VALIDATORS = {
    item_id: ->(value) { valid_id?(value) },
    item_ids: ->(value) { value.is_a?(Array) && value.size == 2 && value.all? { |id| valid_id?(id) } },
    variant_id: ->(value) { valid_id?(value) },
    query: ->(value) { bounded_string?(value, Plugent::Assistant::Retrieval::QUERY_LIMIT) },
    scope_sku: ->(value) { bounded_string?(value, 80) && value[Plugent::Assistant::Router::SKU] == value },
    zone_alias: ->(value) { bounded_string?(value, Plugent::Assistant::Retrieval::QUERY_LIMIT) },
    lexical: ->(value) { value == '' || bounded_string?(value, MAX_TEXT * 4) },
    category: ->(value) { Plugent::Assistant::Router::CATEGORY.value?(value) },
    color: ->(value) { Plugent::Assistant::PhotoColourHint::NAMES.key?(value) },
    limit: ->(value) { value.is_a?(BigDecimal) && value.finite? && value >= 0 && value < 10_000_000_000 },
    codes: ->(value) { valid_codes?(value) },
    variant_options: ->(value) { valid_variant_options?(value) },
    named_lookup: BOOLEAN_FIELD,
    policy_window: BOOLEAN_FIELD,
    current_hours: BOOLEAN_FIELD
  }.freeze
  ROUTES = {
    'price' => [:find_product, PRODUCT_FIELDS],
    'stock' => [:find_product, PRODUCT_FIELDS],
    'lookup' => [:find_product, PRODUCT_FIELDS],
    'recorded_attribute' => [:find_product, %i[item_id]],
    'variant_price' => [:check_variant, %i[item_id variant_id]],
    'variant_stock' => [:check_variant, %i[item_id variant_id]],
    'category_search' => [:find_product, %i[lexical category color]],
    'budget' => [:find_product, %i[limit category]],
    'cheaper' => [:find_product, %i[query item_id lexical]],
    'compare' => [:find_product, %i[codes item_ids lexical]],
    'faq' => [:get_policy, %i[query policy_window current_hours item_id scope_sku]],
    'visit_fee' => [:clarify, %i[query]],
    'repair_quote' => [:request_handoff, %i[query lexical]],
    'delivery' => [:quote_delivery, %i[zone_alias]]
  }.merge(
    %w[greeting media clarify_product address delivery_eta].index_with { [:clarify, []] },
    %w[human order_status payment_proof].index_with { [:request_handoff, []] },
    %w[voice order_lookup unsupported].index_with { [:fallback, []] }
  ).freeze

  # Text retains the original script and punctuation for language and reply formatting.
  # Router handles the normalization used by deterministic matching.
  def self.call(message:, context:)
    return [] unless message.is_a?(Hash) && context.is_a?(Hash) && LANGUAGES.include?(message[:locale])

    routes_for(message, context).map { |route| action(with_confirmed_variant(route, context)) }
  end

  def self.human_requested?(text)
    HUMAN_REQUEST.match?(text) && !PAYMENT_PROOF.match?(text)
  end

  def self.payment_question?(text)
    return false if PAYMENT_PROOF.match?(text)

    /can\ i\ pay|do\ you\ (?:take|accept)\ (?:bkash|nagad)|how\ (?:do|can)\ i\ pay|what.s\ your\ number|
      payment\ method|কীভাবে\ পেমেন্ট|advance.{0,30}(?:hobe|dite)/ix.match?(text)
  end

  def self.payment_proof?(text, payment_question: payment_question?(text))
    PAYMENT_PROOF.match?(text) || (!payment_question && PAYMENT.match?(text))
  end

  def self.language_for(text)
    Plugent::Assistant::Router.new.language_for(text) if text_encoding?(text)
  end

  def self.prior_pair?(text)
    Plugent::Assistant::Router::PRIOR_PAIR.match?(text) && Plugent::Assistant::Router::COMPARE.match?(text)
  end

  def self.text_encoding?(text)
    text.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(text.encoding) && text.valid_encoding?
  end

  def self.valid_text?(text)
    text_encoding?(text) && text.length.between?(1, MAX_TEXT) && text.exclude?("\0") && text.unicode_normalize(:nfkc).strip.present?
  end

  # The caller supplies its own trusted context when checking references. Retrieval still
  # resolves those references under the current shop and requires visible catalogue records.
  def self.valid_actions?(actions, context:)
    return false unless context.is_a?(Hash) && valid_action_count?(actions)
    return false unless actions.all? { |candidate| valid_action?(candidate, context) }

    actions.one? || actions.none? { |candidate| candidate.type == :request_handoff }
  end

  def self.routes_for(message, context)
    event, text = message.values_at(:event, :text)
    return [{ intent: 'payment_proof' }] if event == 'payment_proof'
    return [{ intent: 'human' }] if HANDOFF_EVENTS.include?(event)
    return [] unless %w[text photo].include?(event) && valid_text?(text)

    route = text_route(text, context)
    route[:intent] == 'compound' ? route.fetch(:parts) : [route]
  end

  def self.text_route(text, context)
    normalized = text.unicode_normalize(:nfkc).strip
    return { intent: 'human' } if human_requested?(normalized)
    return { intent: 'payment_proof' } if payment_proof?(normalized)

    fields = %i[item_id item_ids trusted_item verified_area remembered_area pending_delivery_area]
    Plugent::Assistant::Router.new.call(text, context: context.slice(*fields))
  end

  def self.valid_action_count?(actions)
    actions.is_a?(Array) && actions.size.between?(1, MAX_ACTIONS)
  end

  def self.action(route)
    type = action_type(route, ROUTES.fetch(route.fetch(:intent)).first)
    fields = route.compact
    # Three or more codes already take the existing ambiguous-comparison path.
    fields[:codes] = fields[:codes].first(3).freeze if fields[:codes]
    fields[:item_ids] = fields[:item_ids].dup.freeze if fields[:item_ids]
    fields[:variant_options] = fields[:variant_options].dup.freeze if fields[:variant_options]
    Action.new(type: type, fields: fields.freeze)
  end

  def self.with_confirmed_variant(route, context)
    return route unless %w[price stock].include?(route[:intent]) && route[:item_id] &&
                        route[:item_id] == context[:item_id] && context[:variant_id] && route[:variant_options].blank?

    { intent: "variant_#{route.fetch(:intent)}", item_id: route.fetch(:item_id), variant_id: context[:variant_id] }
  end

  def self.valid_action?(candidate, context)
    return false unless candidate.is_a?(Action) && candidate.fields.is_a?(Hash)

    fields = candidate.fields
    type, allowed = ROUTES[fields[:intent]]
    return false unless type && action_type(fields, type) == candidate.type

    valid_fields?(fields, allowed, context)
  end

  def self.valid_fields?(fields, allowed, context)
    return false unless required_fields?(fields)

    fields.except(:intent).all? do |key, value|
      allowed.include?(key) && FIELD_VALIDATORS.fetch(key).call(value) && valid_reference?(key, value, context)
    end
  end

  def self.action_type(fields, default_type)
    return :check_variant if Plugent::Assistant::Router::PRODUCT_FACTS.include?(fields[:intent]) && fields[:variant_options].present?

    default_type
  end

  def self.required_fields?(fields)
    case fields[:intent]
    when 'faq' then Plugent::Assistant::Router::FAQ.value?(fields[:query]) || fields[:query] == 'payment_terms'
    when 'variant_price', 'variant_stock' then fields.values_at(:item_id, :variant_id).all?
    when 'category_search' then fields.key?(:category) && fields.key?(:lexical)
    when 'recorded_attribute' then fields.key?(:item_id)
    else true
    end
  end

  def self.valid_reference?(key, value, context)
    return true unless %i[item_id item_ids variant_id].include?(key)

    value == context[key]
  end

  def self.valid_codes?(codes)
    return false unless codes.is_a?(Array) && codes.size <= 3

    codes.all? do |code|
      bounded_string?(code, Plugent::Assistant::Retrieval::QUERY_LIMIT) && Plugent::Assistant::Router::SKU.match?(code)
    end
  end

  def self.valid_variant_options?(options)
    options.is_a?(Hash) && options.all? { |option, hint| VARIANT_OPTIONS.include?(option) && bounded_string?(hint, 16) }
  end

  def self.valid_id?(value)
    value.is_a?(Integer) && value.between?(1, MAX_ID)
  end

  def self.bounded_string?(value, max)
    text_encoding?(value) && value.length.between?(1, max) && value.exclude?("\0")
  end

  private_class_method :routes_for, :text_route, :action, :with_confirmed_variant, :valid_action_count?, :valid_action?,
                       :valid_fields?, :action_type, :required_fields?, :valid_reference?, :valid_codes?, :valid_variant_options?,
                       :valid_id?, :bounded_string?
end
