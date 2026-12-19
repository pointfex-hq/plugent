# frozen_string_literal: true

module Plugent::Assistant::Agent::PublicAttributes
  PORTION = /\A([1-9][0-9]?)\s*(?:servings?|portions?)\z/i
  WORDING = {
    'en' => ['Warranty: %<value>s months', 'Portion: %<value>s servings'],
    'banglish' => ['Warranty: %<value>s mash', 'Portion: %<value>s serving'],
    'bn' => ['ওয়ারেন্টি: %<value>s মাস', 'পরিমাণ: %<value>s পরিবেশন']
  }.freeze

  module_function

  def facts(item, label, language, recommender, &)
    fields = read(item[:custom_fields], language).transform_values { |text| "#{label} — #{text}" }
    material = item.dig(:custom_fields, 'material')
    if material.is_a?(String) && material.present?
      text = language == 'bn' ? "#{label} — উপাদান: #{material}" : "#{label} — #{material}"
      fields['material'] = text
      match = recommender.material_match_text(material, text)
      fields['material_match'] = match if match
    end
    details = item.fetch(:custom_fields, {}).to_h.slice(*Plugent::CatalogueFields::PUBLIC_CUSTOM_FIELDS)
    details.except!('material', 'warranty_months', 'portion', 'allergens')
    details.each do |key, value|
      next unless value.is_a?(String) || value.is_a?(Numeric)
      next if Plugent::Assistant::Agent::DirectReplyBoundary.protected_claim?(value.to_s)

      fields[key] = "#{label} — #{key.humanize}: #{value}"
    end
    item.fetch(:field_labels, {}).each do |key, title|
      value = item.dig(:custom_fields, key)
      next if value.nil? || value.is_a?(Hash)
      next if Plugent::Assistant::Agent::DirectReplyBoundary.protected_claim?("#{title} #{value}")

      fields[key] = "#{label} — #{title}: #{Array(value).join(', ')}"
    end
    description = item[:description].to_s
    if description.present? && description.size < 1200 && !Plugent::Assistant::Agent::DirectReplyBoundary.protected_claim?(description)
      fields['description'] = "#{label} — #{description}"
    end
    fields.filter_map(&)
  end

  def read(fields, language)
    return {} unless fields.is_a?(Hash)

    warranty = fields['warranty_months']
    portion = portion_count(fields['portion'])
    words = WORDING.fetch(language, WORDING.fetch('bn'))
    {
      'warranty_months' => (format(words[0], value: warranty) if warranty.is_a?(Integer) && warranty.between?(0, 240)),
      'portion' => (format(words[1], value: portion) if portion)
    }.compact
  end

  def portion_count(value)
    PORTION.match(value)[1] if value.is_a?(String) && PORTION.match?(value)
  end
end
