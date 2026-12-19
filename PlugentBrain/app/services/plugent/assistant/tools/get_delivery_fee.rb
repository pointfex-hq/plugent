# frozen_string_literal: true

class Plugent::Assistant::Tools::GetDeliveryFee
  Matching = Plugent::Assistant::Tools::TextMatching

  EXPLICIT_INSIDE = /\b(?:inside\s+dhaka|dhaka\s+city|dhaka\s+metro|dhakar\s+(?:bhitor\w*|vitor\w*))\b|ঢাকার\s*(?:ভিতরে|ভেতরে)|ঢাকা\s*সিটি/i
  EXPLICIT_OUTSIDE = /\b(?:outside\s+dhaka|out\s+of\s+dhaka|dhakar\s+bair\w*)\b|ঢাকার\s*বাইরে/i
  INSIDE_AREAS = %w[
    banani dhanmondi gulshan uttara mirpur mohammadpur wari motijheel badda rampura
    khilgaon bashundhara farmgate tejgaon jatrabari shyamoli lalmatia baridhara
    বনানী ধানমন্ডি গুলশান উত্তরা মিরপুর মোহাম্মদপুর ওয়ারী ওযারী মতিঝিল বাড্ডা রামপুরা খিলগাঁও বসুন্ধরা
  ].freeze
  OUTSIDE_AREAS = %w[
    chattogram chittagong ctg rajshahi sylhet khulna barishal barisal rangpur mymensingh
    cumilla comilla bogura bogra jessore jashore cox coxsbazar dinajpur pabna
    চট্টগ্রাম রাজশাহী সিলেট খুলনা বরিশাল রংপুর ময়মনসিংহ ময়মনসিংহ কুমিল্লা বগুড়া যশোর কক্সবাজার
  ].freeze
  REVIEW_AREAS = %w[savar gazipur narayanganj keraniganj tongi সাভার গাজীপুর নারায়ণগঞ্জ নারায়ণগঞ্জ কেরানীগঞ্জ টঙ্গী].freeze

  SCHEMA = {
    type: 'object',
    properties: {
      location: { type: 'string', maxLength: 120 },
      item_id: { type: 'integer', minimum: 1 }
    },
    required: []
  }.freeze

  def call(arguments:, context:)
    location = arguments['location'].to_s.strip.presence
    item_id = arguments['item_id']
    item_ids = Plugent::AssistantContext.valid_account_id?(item_id) ? [item_id] : nil
    context.with_read_access do |account|
      result = read_setting(Plugent::Facts.source::BusinessSetting.find_by(account_id: account.id), location)
      apply_delivery_policy(account.id, item_ids, result)
    end
  end

  # Called inside the quote's scoped read-only transaction.
  def read_setting(setting, location)
    return { ok: true, data: { configured: false, mode: 'unconfigured', needs_location: false }, sources: [] } unless setting&.delivery_configured?

    build_delivery_result(setting, location)
  end

  private

  def build_delivery_result(setting, location)
    source = {
      id: setting.id, kind: 'business_setting', label: 'Delivery settings', revision: setting.revision,
      fields_used: %w[delivery_fee_bdt delivery_fee_inside_dhaka_bdt delivery_fee_outside_dhaka_bdt]
    }
    return { ok: true, data: flat_fee_data(setting), sources: [source] } unless zoned?(setting)

    { ok: true, data: zoned_fee_data(setting, location), sources: [source] }
  end

  def apply_delivery_policy(account_id, item_ids, result)
    return result unless result.dig(:data, :configured)

    if Plugent::Assistant::DeliveryPolicyEligibility.qualifying_policies?(account_id: account_id, item_ids: item_ids)
      return result.merge(data: result.fetch(:data).merge(
        fee_bdt: nil, inside_dhaka_fee_bdt: nil, outside_dhaka_fee_bdt: nil, policy_qualified: true
      ))
    end

    result.merge(internal_meta: { item_ids: Array(item_ids) })
  end

  def zoned?(setting)
    setting.delivery_mode == 'zoned'
  end

  def flat_fee_data(setting)
    {
      configured: true,
      mode: 'flat',
      fee_bdt: Matching.format_money(setting.delivery_fee_bdt),
      needs_location: false
    }
  end

  def zoned_fee_data(setting, location)
    inside = Matching.format_money(setting.delivery_fee_inside_dhaka_bdt) if setting.delivery_fee_inside_dhaka_bdt
    outside = Matching.format_money(setting.delivery_fee_outside_dhaka_bdt) if setting.delivery_fee_outside_dhaka_bdt
    zone = classify_location(location)
    fee = fee_for_zone(zone, inside, outside)
    {
      configured: true,
      mode: 'zoned',
      location: location,
      zone: zone,
      fee_bdt: fee,
      inside_dhaka_fee_bdt: inside,
      outside_dhaka_fee_bdt: outside,
      needs_location: fee.nil?
    }
  end

  def fee_for_zone(zone, inside, outside)
    case zone
    when 'inside_dhaka' then inside
    when 'outside_dhaka' then outside
    end
  end

  def classify_location(location)
    return 'unspecified' if location.blank?

    normalized = Matching.normalize(location)
    inside = EXPLICIT_INSIDE.match?(normalized) || matches_any?(normalized, INSIDE_AREAS)
    outside = EXPLICIT_OUTSIDE.match?(normalized) || matches_any?(normalized, OUTSIDE_AREAS)
    return 'needs_clarification' if inside && outside
    return 'outside_dhaka' if EXPLICIT_OUTSIDE.match?(normalized)
    return 'inside_dhaka' if EXPLICIT_INSIDE.match?(normalized)
    return 'needs_clarification' if matches_any?(normalized, REVIEW_AREAS)
    return 'outside_dhaka' if matches_any?(normalized, OUTSIDE_AREAS)
    return 'inside_dhaka' if matches_any?(normalized, INSIDE_AREAS)

    pilot_zone(normalized)
  end

  def matches_any?(normalized, terms)
    terms.any? { |term| normalized.include?(Matching.normalize(term)) }
  end

  def pilot_zone(normalized)
    entry = pilot_entries.find do |item|
      Array(item['aliases']).any? { |alias_name| Matching.normalize(alias_name) == normalized }
    end
    return 'unknown' unless entry
    return 'needs_clarification' if entry['needs_review']
    return 'inside_dhaka' if entry['zone'] == 'inside'
    return 'outside_dhaka' if entry['zone'] == 'outside'

    'unknown'
  end

  def pilot_entries
    @pilot_entries ||= begin
      path = Rails.root.join('config/plugent_delivery_zones.json')
      File.exist?(path) ? JSON.parse(File.read(path)).fetch('entries', []) : []
    end
  end
end
