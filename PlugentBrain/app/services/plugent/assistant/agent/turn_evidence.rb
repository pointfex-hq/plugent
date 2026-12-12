# frozen_string_literal: true

# One instance per authorized turn. Each handle selects exactly one field at one
# revision. The provider can copy a claim descriptor, but cannot supply its value.
class Plugent::Assistant::Agent::TurnEvidence
  Templates = Plugent::Assistant::ReplyTemplates
  Fact = Data.define(:claim, :text, :sources)
  STOCK = {
    'in_stock' => ['available', 'stock-e ache', 'স্টকে আছে'],
    'out_of_stock' => ['out of stock', 'stock-e nei', 'স্টকে নেই'],
    'unknown' => ['availability unknown', 'stock confirm kora jayni', 'স্টক নিশ্চিত নয়']
  }.freeze

  def initialize(account_id:, language:, question:)
    @account_id = account_id
    @language = language
    @question = question.unicode_normalize(:nfkc).downcase
    @requested_skus = @question.scan(Plugent::Assistant::Router::SKU)
    @requested_sizes = @question.gsub(Plugent::Assistant::Router::SKU, '').scan(/(?<![\p{Alnum}'’])(xs|s|m|l|xl|xxl)\b/).flatten.uniq
    @requested_colour = Plugent::Assistant::PhotoColourHint.from_caption(@question)
    @facts = {}
    @revisions = {}
    @policies = Set.new
  end

  def attach(tool, payload, account_id:, byte_limit:)
    return payload unless account_id == @account_id && payload[:ok] == true

    candidates = candidates_for(tool, payload)
    return payload if candidates.empty?

    enriched = payload.merge(claims: candidates.map(&:claim))
    return { ok: false, error: 'tool_result_too_large' } if JSON.generate(enriched).bytesize > byte_limit

    candidates.each { |fact| remember(fact) }
    enriched
  end

  def resolve(claim)
    return unless claim.is_a?(Hash)

    fact = @facts[claim['ref']]
    return unless fact && fact.claim.eql?(claim)
    return unless current_read?(fact)
    return if claim['kind'] == 'policy' && @policies.size != 1

    fact
  end

  private

  def remember(fact)
    @facts[fact.claim.fetch('ref')] = fact
    fact.sources.each { |record| @revisions[record.values_at(:kind, :id)] = record[:revision] }
  end

  def current_read?(fact)
    fact.sources.all? { |record| @revisions[record.values_at(:kind, :id)] == record[:revision] }
  end

  def candidates_for(tool, payload)
    case tool
    when 'get_product_details' then product_facts(payload)
    when 'get_delivery_fee' then fee_facts(payload)
    when 'search_shop_knowledge' then policy_facts(payload)
    else []
    end
  end

  def source(record, kind, label, field)
    return unless record[:id].is_a?(Integer) && record[:revision].is_a?(Integer) && label.is_a?(String) && label.present?

    { kind: kind, id: record[:id], revision: record[:revision], label: label, fields_used: [field] }
  end

  def fact(kind, text, sources)
    return if sources.any?(&:nil?)

    record = sources.last
    descriptor = { 'kind' => kind, 'id' => record[:id], 'revision' => record[:revision], 'ref' => SecureRandom.hex(8) }
    if record[:kind] == 'variant'
      descriptor['item_id'] = sources.first[:id]
      descriptor['item_revision'] = sources.first[:revision]
    end
    Fact.new(descriptor, text, sources)
  end

  def product_facts(payload)
    item = payload.dig(:data, :item)
    return [] unless eligible_product?(payload, item)

    label = Templates.name(item.stringify_keys, @language)
    variants = Array(item[:variants])
    colour_option = @requested_colour && variants.any? { |variant| variant[:options].key?('color') }
    facts = material_facts(item, label)
    facts.concat(item_values(item, item, label)) if @requested_sizes.empty? && !colour_option
    facts.concat(variant_facts(item, variants, colour_option))
    facts.compact
  end

  def eligible_product?(payload, item)
    return false unless payload.dig(:data, :found) && item && matching_source(payload, item, 'catalogue_item')

    @requested_skus.empty? || @requested_skus.include?(item[:sku].to_s.downcase)
  end

  def variant_facts(item, variants, colour_option)
    variants.flat_map do |variant|
      options = variant[:options]
      next [] unless @requested_sizes.empty? || @requested_sizes.include?(options['size'].to_s.downcase)
      next [] if colour_option && Plugent::Assistant::PhotoColourHint.from_catalogue(options['color']) != @requested_colour

      label = Templates.item_label(item.stringify_keys, options, @language)
      item_values(item, variant, label)
    end
  end

  def material_facts(item, label)
    material = item.dig(:custom_fields, 'material')
    return [] unless material.is_a?(String) && material.present?

    sources = [source(item, 'catalogue_item', label, 'material')]
    text = "#{label} — #{material}"
    facts = [fact('material', text, sources)]
    if requested_material?(material)
      intro = localized(['A material match', 'Material-er mil', 'উপাদানের মিল'])
      facts << fact('material_match', "#{intro} — #{text}", sources)
    end
    facts
  end

  def requested_material?(material)
    value = material.unicode_normalize(:nfkc).downcase.strip.delete_prefix('100% ').strip
    return false unless value.match?(/\A[\p{L}\p{M} ]{2,40}\z/)

    @question.match?(/\A(?:recommend|suggest) (?:something (?:made of|in) |an? )?#{Regexp.escape(value)}(?: item)?[.!?]?\z/)
  end

  def item_values(item, record, label)
    variant = !item.equal?(record)
    kind = variant ? 'variant' : 'catalogue_item'
    parent = variant ? [source(item, 'catalogue_item', item[:name], 'name')] : []
    state = STOCK[record[:stock_state]]
    availability = fact('availability', "#{label} — #{localized(state)}", parent + [source(record, kind, label, 'stock_state')]) if state
    [availability, price_fact(item, record, label, kind)].compact
  end

  def price_fact(item, record, label, kind)
    variant = kind == 'variant'
    price = variant ? record[:effective_price_bdt] : record[:price_bdt]
    sources = variant ? [parent_price_source(item, record)] : []
    sources << source(record, kind, label, 'price_bdt')
    return fact('price', "#{label} — ৳#{price}", sources) if Plugent::Money.valid?(price)
    return unless price.nil? && item[:price_mode] == 'quote'

    sources = [source(item, kind, label, 'price_mode')] unless variant
    fact('quote', format(Templates.words(@language).fetch(:quote), item: label), sources)
  end

  def parent_price_source(item, variant)
    field = if variant[:price_bdt].present?
              'name'
            elsif item[:price_mode] == 'quote'
              'price_mode'
            else
              'price_bdt'
            end
    source(item, 'catalogue_item', item[:name], field)
  end

  def matching_source(payload, record, kind)
    Array(payload[:sources]).find { |s| s[:kind] == kind && s[:id] == record[:id] && s[:revision] == record[:revision] }
  end

  def fee_facts(payload)
    data = payload.fetch(:data)
    setting = Array(payload[:sources]).find { |s| s[:kind] == 'business_setting' }
    return [] unless setting && data[:configured] && Plugent::Money.valid?(data[:fee_bdt])

    return [] unless resolved_zone?(data)

    field = {
      'inside_dhaka' => 'delivery_fee_inside_dhaka_bdt', 'outside_dhaka' => 'delivery_fee_outside_dhaka_bdt'
    }.fetch(data[:zone], 'delivery_fee_bdt')
    text = Templates.delivery(data[:fee_bdt], data[:zone].to_s.tr('_', ' '), @language)
    [fact('fee', text, [source(setting, 'business_setting', 'Delivery settings', field)])].compact
  end

  def resolved_zone?(data)
    return data[:zone].nil? if data[:mode] == 'flat'

    data[:mode] == 'zoned' && %w[inside_dhaka outside_dhaka].include?(data[:zone])
  end

  def policy_facts(payload)
    data = payload.fetch(:data)
    @policies << :ambiguous if data[:ambiguous]
    Array(data[:entries]).filter_map do |entry|
      @policies << [entry[:id], entry[:revision]]
      next unless matching_source(payload, entry, 'faq') && complete_body?(entry)

      text = [entry[:scope_label], entry[:title], entry[:body]].compact.join(' — ')
      text += " (#{entry[:expires_at]})" if entry[:expires_at]
      fact('policy', text, [source(entry, 'faq', entry[:title], 'body')])
    end
  end

  def complete_body?(entry)
    entry[:body_complete] == true && entry[:body].is_a?(String) && entry[:body].present?
  end

  def localized(values)
    values.fetch({ 'en' => 0, 'banglish' => 1 }.fetch(@language, 2))
  end
end
