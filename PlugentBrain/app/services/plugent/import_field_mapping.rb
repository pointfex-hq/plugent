# frozen_string_literal: true

class Plugent::ImportFieldMapping
  EXTRA = %w[kind category parent_ref variant_price_bdt variant_stock].freeze
  # Only common catalogue headings. Shop-specific vocabulary comes from field labels and aliases.
  HEADINGS = {
    'name' => %w[product product_name item item_name title নাম],
    'sku' => %w[product_code item_code],
    'price_bdt' => %w[price selling_price দাম মূল্য],
    'stock' => %w[quantity qty স্টক]
  }.freeze
  DIGITS = '০১২৩৪৫৬৭৮৯'
  FORMULA = /\A[=+@-]/
  NUMBER = /\A(\d+(?:[.,]\d+)?)\s*(.*)\z/

  attr_reader :definitions

  def initialize(account, headers)
    @headers = headers
    @definitions = Plugent::ShopField.where(account_id: account.id).where.not(publication: 'retired')
                                     .reject { |field| field.definition['kind'] == 'topic' }.index_by(&:storage_key)
  end

  def destinations
    ((@headers - ['image_reference']) + EXTRA + definitions.keys).uniq
  end

  def inspect_columns(headers, row)
    samples = headers.each_index.map { |index| sample(row[index]) }
    suggestions = headers.zip(row).to_h.filter_map do |header, value|
      key = suggest(header)
      [header, key] if key && compatible_sample?(key, value.to_s.strip)
    end.to_h
    candidates = headers.reject { |header| suggestions.key?(header) || suggest(header) }.map do |header|
      { label: header, public: false }
    end
    labels = definitions.transform_values { |field| field.definition.slice('label', 'unit', 'kind').merge('publication' => field.publication) }
    { headers: headers, new_columns: candidates, samples: samples, suggestions: suggestions, fields: destinations, definitions: labels,
      required_fields: Plugent::CatalogueCsv::REQUIRED_DESTINATIONS }
  end

  def resolve(headers, mapping, updates: false)
    invalid! unless mapping.values.sort == headers.sort
    mapping.each do |key, header|
      next if allowed?(key, headers.index(header))

      invalid!
    end
    invalid! unless (updates && mapping.key?('sku')) || (mapping.key?('name') && mapping.keys.intersect?(%w[price_mode price_bdt]))
    mapping.slice(*destinations).transform_values { |header| headers.index(header) }
  rescue ArgumentError
    invalid!
  end

  def extract(values, columns)
    fields = @headers.index_with { '' }
    columns.each do |key, index|
      text = values[index].to_s.strip
      validate_cell!(key, text)

      fields[key] = text
    end
    fields['price_mode'] = 'fixed' if columns.key?('price_bdt') && !columns.key?('price_mode')
    fields
  end

  def apply!(item, fields)
    options = {}
    fields.slice(*definitions.keys).each do |key, raw|
      next if raw.empty?

      field = definitions.fetch(key)
      raise ArgumentError unless applicable?(field, item)

      value = typed(field, raw)
      if field.definition['kind'] == 'axis'
        options[key] = value.to_s
      else
        item.custom_fields[key] = value
      end
    end
    check_bounds!(item, options)
    options
  end

  def check_bounds!(item, options)
    raise ArgumentError if options.size > 6 || item.custom_fields.size > Plugent::CatalogueFields::MAX_DETAILS
    raise ArgumentError if options.values.any? { |entry| entry.length > 80 }
  end

  def self.price(value)
    text = value.to_s.tr(DIGITS, '0123456789').sub(/\A৳\s*/, '').sub(/\s*BDT\z/i, '')
    text = text.delete(',') if text.match?(/\A[1-9]\d{0,2}(?:,\d{3})+(?:\.\d{1,2})?\z/)
    raise ArgumentError if value.present? && text.blank?

    decimal(text)
  end

  def self.decimal(value)
    normalized = value.tr(DIGITS, '0123456789')
    raise ArgumentError if normalized.include?(',') && !/\A\d+,\d{1,2}\z/.match?(normalized)

    normalized.tr(',', '.')
  end

  private

  def validate_cell!(key, text)
    return if %w[price_bdt stock variant_price_bdt variant_stock].include?(key)

    normalized = text.unicode_normalize(:nfkc).gsub(/\p{Cf}/, '').strip
    raise ArgumentError if FORMULA.match?(normalized)
    return if %w[sku parent_ref].include?(key)

    guard = Plugent::Assistant::PreviewInput
    raise ArgumentError if guard::CREDENTIAL.match?(normalized) || guard::CONTACT.match?(normalized)
  end

  def allowed?(key, index)
    destinations.include?(key) || key == "skip_#{index}"
  end

  def invalid!
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_csv_mapping')
  end

  def sample(value)
    text = value.to_s.truncate(64)
    guard = Plugent::Assistant::PreviewInput
    return '' if guard::CREDENTIAL.match?(text) || guard::CONTACT.match?(text) || FORMULA.match?(text.strip)

    text
  end

  def compatible_sample?(key, text)
    return true if text.empty?

    validate_cell!(key, text)
    return !typed(definitions[key], text).nil? if definitions.key?(key)
    return %w[product service].include?(text) if key == 'kind'
    return %w[fixed quote].include?(text) if key == 'price_mode'

    valid_number?(key, text.tr(DIGITS, '0123456789'))
  rescue ArgumentError
    false
  end

  def valid_number?(key, text)
    if %w[price_bdt variant_price_bdt].include?(key)
      amount = self.class.price(text)
      return Plugent::Money.valid?(amount) && BigDecimal(amount).positive?
    end
    range = Plugent::Templates::INTEGER_FIELDS[key]
    range = 0..2_147_483_647 if %w[stock variant_stock].include?(key)
    !range || (Plugent::CatalogueCsv::INTEGER.match?(text) && range.cover?(text.to_i))
  end

  def suggest(header)
    name = normalized_name(header)
    matches = destinations.select do |key|
      labels = definitions[key]&.names || [key, *HEADINGS[key]]
      labels.any? { |label| normalized_name(label) == name }
    end
    matches.first if matches.one?
  end

  def normalized_name(value)
    value.unicode_normalize(:nfkc).downcase.gsub(/[[:space:]_-]+/, '')
  end

  def applicable?(field, item)
    field.definition['scope'] == 'shop' || (field.definition['scope'] == 'category' && field.definition['category'] == item.category)
  end

  def typed(field, raw)
    type = field.definition['type']
    return field.decode(raw) unless %w[decimal integer].include?(type)

    match = NUMBER.match(raw.tr(DIGITS, '0123456789'))
    raise ArgumentError unless match

    value = self.class.decimal(match[1])
    suffix = match[2]
    unit = field.definition['unit']
    return field.decode(value) if suffix.empty? || suffix == unit

    converted = Plugent::ShopFieldRegistry.convert(value, from: suffix, to: unit)
    field.decode(converted.to_s('F').delete_suffix('.0'))
  end
end
