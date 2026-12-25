# frozen_string_literal: true

# Only the configured flat rate or a confirmed coverage entry can resolve a fee.
# Legacy substring lists and model-supplied zone IDs are not evidence.
class Plugent::Assistant::Tools::AgenticDelivery < Plugent::Assistant::Tools::GetDeliveryFee
  def candidates(text)
    normalized = Matching.normalize(text)
    pilot_entries.select do |entry|
      Array(entry['aliases']).any? do |name|
        term = Matching.normalize(name)
        term.present? && normalized.match?(/(?<![\p{L}\p{M}\p{N}])#{Regexp.escape(term)}(?![\p{L}\p{M}\p{N}])/u)
      end
    end
  end

  # Derive alternatives only after applying policy. A policy can suppress fees.
  def self.zone_fees(data)
    return {} unless data[:mode] == 'zoned' && data[:needs_location] && !data[:policy_qualified]

    { 'inside_dhaka' => data[:inside_dhaka_fee_bdt], 'outside_dhaka' => data[:outside_dhaka_fee_bdt] }.compact
  end

  private

  def apply_delivery_policy(account_id, item_ids, result)
    checked = super
    data = checked.fetch(:data)
    if data[:policy_qualified]
      data[:matched_zone] = nil
    elsif (fees = self.class.zone_fees(data)).any?
      data.merge!(needs_zone_choice: true, zone_fees_bdt: fees)
    end
    checked
  end

  def classify_location(location)
    return 'unspecified' if location.blank?
    return 'needs_clarification' if candidates(location).many?

    pilot_zone(Matching.normalize(location))
  end

  def zoned_fee_data(setting, location)
    data = super
    data.merge(ambiguous: data[:zone] == 'needs_clarification',
               matched_zone: (data[:zone] if data[:fee_bdt]),
               candidate_zones: candidates(location).map { |entry| entry['key'] })
  end
end
