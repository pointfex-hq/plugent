# frozen_string_literal: true

module Plugent::Assistant::Agent::QuoteReply
  WORDS = {
    'en' => ['Subtotal', 'Delivery', 'Total', 'I can’t confirm the delivery fee yet.'],
    'banglish' => ['Delivery chara', 'Delivery', 'Mot', 'Delivery fee ekhono confirm korte parchi na.'],
    'bn' => ['ডেলিভারি ছাড়া', 'ডেলিভারি ফি', 'মোট', 'ডেলিভারি ফি এখনো নিশ্চিত করতে পারছি না।']
  }.freeze

  module_function

  def render(data, language)
    subtotal, fee, total = data.values_at(:subtotal_bdt, :delivery_fee_bdt, :total_bdt)
    return unless Plugent::Money.valid?(subtotal)
    return unless (fee.nil? && total.nil?) || [fee, total].all? { |amount| Plugent::Money.valid?(amount) }

    words = WORDS.fetch(language, WORDS.fetch('bn'))
    base = "#{words[0]} ৳#{subtotal}."
    total ? "#{base} #{words[1]} ৳#{fee}. #{words[2]} ৳#{total}." : "#{base} #{words[3]}"
  end

  def verified_meta(payload, account_id:)
    meta = payload[:internal_meta]
    return { items: {}, variants: {} } unless meta.is_a?(Hash) && meta[:account_id] == account_id

    sources = Array(payload[:sources])
    items = index_verified_items(meta[:items], sources)
    variants = index_verified_variants(meta[:variants], sources, items)
    { items: items, variants: variants }
  end

  def fee_facts(payload, language)
    data = payload.fetch(:data)
    setting = Array(payload[:sources]).find { |s| s[:kind] == 'business_setting' }
    return [] if data[:policy_qualified] == true
    return [] unless setting && data[:configured] && Plugent::Money.valid?(data[:fee_bdt]) && resolved_zone?(data)

    field = { 'inside_dhaka' => 'delivery_fee_inside_dhaka_bdt', 'outside_dhaka' => 'delivery_fee_outside_dhaka_bdt' }
            .fetch(data[:zone], 'delivery_fee_bdt')
    text = Plugent::Assistant::ReplyTemplates.delivery(data[:fee_bdt], data[:zone].to_s.tr('_', ' '), language)
    [yield('fee', text, [fee_source(setting, field)])].compact
  end

  def policy_fact_entry(payload, entry)
    return unless valid_policy_entry?(payload, entry)

    text = [entry[:scope_label], entry[:title], entry[:body]].compact.join(' — ')
    src = { kind: 'faq', id: entry[:id], revision: entry[:revision], label: entry[:title], fields_used: ['body'] }
    yield('policy', entry[:expires_at] ? "#{text} (#{entry[:expires_at]})" : text, [src])
  end

  def valid_policy_entry?(payload, entry)
    body = entry[:body]
    body.is_a?(String) && body.present? && entry[:body_complete] == true &&
      source_matches?(Array(payload[:sources]), 'faq', entry[:id], entry[:revision]) &&
      positive_int?(entry[:id]) && positive_int?(entry[:revision]) && entry[:title].present?
  end

  def delivery_dependencies_for_fee(payload)
    item_ids = Array(payload.dig(:internal_meta, :item_ids)).select { |id| id.is_a?(Integer) && id.positive? }.uniq
    [{ 'kind' => 'delivery_policy_absent', 'item_ids' => item_ids }]
  end

  def delivery_dependencies_for_quote(payload)
    return [] unless Plugent::Money.valid?(payload.dig(:data, :delivery_fee_bdt))

    item_ids = Array(payload[:sources]).filter_map { |s| s[:id] if s.is_a?(Hash) && s[:kind] == 'catalogue_item' }.uniq
    [{ 'kind' => 'delivery_policy_absent', 'item_ids' => item_ids }]
  end

  def merge_dependencies(facts, fact_dependencies)
    Array(facts).flat_map { |entry| fact_dependencies[entry.claim['ref']] || [] }.uniq
  end

  def resolved_zone?(data)
    data[:mode] == 'flat' ? data[:zone].nil? : %w[inside_dhaka outside_dhaka].include?(data[:zone]) && data[:mode] == 'zoned'
  end

  def fee_source(setting, field)
    return unless setting[:id].is_a?(Integer) && setting[:revision].is_a?(Integer)

    { kind: 'business_setting', id: setting[:id], revision: setting[:revision], label: 'Delivery settings', fields_used: [field] }
  end

  def merge_observed(base, facts, fact_observed)
    Array(facts).each do |entry|
      meta = fact_observed[entry.claim['ref']]
      next unless meta

      base[:items] = base[:items].merge(meta[:items])
      base[:variants] = base[:variants].merge(meta[:variants])
    end
    base
  end

  def index_verified_items(entries, sources)
    Array(entries).each_with_object({}) do |entry, acc|
      next unless entry.is_a?(Hash) && positive_int?(entry[:id]) && entry[:name].is_a?(String) && entry[:name].present?
      next unless source_matches?(sources, 'catalogue_item', entry[:id], entry[:revision])

      acc[entry[:id]] = entry.slice(:id, :name, :sku)
    end
  end

  def index_verified_variants(entries, sources, items)
    Array(entries).each_with_object({}) do |entry, acc|
      next unless entry.is_a?(Hash) && positive_int?(entry[:id]) && items.key?(entry[:item_id])
      next unless source_matches?(sources, 'variant', entry[:id], entry[:revision])

      options = Plugent::CatalogueFields.public_variant_options(entry[:options])
      next if options.empty?

      acc[entry[:id]] = { id: entry[:id], item_id: entry[:item_id], options: options }
    end
  end

  def source_matches?(sources, kind, id, revision)
    sources.any? { |s| s.is_a?(Hash) && s[:kind] == kind && s[:id] == id && s[:revision] == revision }
  end

  def positive_int?(value)
    value.is_a?(Integer) && value.positive?
  end

  private_class_method :index_verified_items, :index_verified_variants, :source_matches?,
                       :positive_int?, :resolved_zone?, :fee_source, :valid_policy_entry?
end
