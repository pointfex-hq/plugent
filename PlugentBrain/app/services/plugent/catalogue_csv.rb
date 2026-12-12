# frozen_string_literal: true

require 'csv'

class Plugent::CatalogueCsv
  MAX_BYTES = 1.megabyte
  MAX_ROWS = 500
  MAX_FIELD_BYTES = 2_048
  MAX_MAPPED_COLUMNS = 100
  REQUIRED_DESTINATIONS = %w[name price_mode].freeze
  BASE_HEADERS = %w[name sku price_mode price_bdt stock image_reference].freeze
  BENGALI_DIGITS = '০১২৩৪৫৬৭৮৯'
  ASCII_DIGITS = '0123456789'
  INTEGER = /\A\d{1,10}\z/

  def self.headers(template)
    BASE_HEADERS + template.fetch(:fields)
  end

  def self.download(template)
    "\uFEFF#{CSV.generate_line(headers(template), row_sep: "\r\n")}"
  end

  def initialize(account, template)
    @account = account
    @template = template
    @headers = self.class.headers(template)
    @notes = []
  end

  def mapping_options(bytes)
    read_csv(bytes) do |csv|
      { headers: mapping_headers(csv.shift), fields: destinations, required_fields: REQUIRED_DESTINATIONS }
    end
  end

  def preview(bytes, mapping: nil)
    parsed = read_csv(bytes) { |csv| parse(csv, mapping) }
    eligible = skip_conflicting_skus(parsed)
    accepted = eligible.map do |number, attrs|
      summary = { row: number, name: attrs['name'], sku: attrs['sku'] }
      mapping ? summary.merge(values: attrs) : summary
    end
    { rows: eligible.map(&:last), accepted: accepted, notes: @notes.sort_by { |note| note[:row] } }
  end

  private

  def read_csv(bytes)
    text = bytes.dup.force_encoding(Encoding::UTF_8)
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_csv') unless text.valid_encoding? && text.exclude?("\0")

    yield CSV.new(text.delete_prefix("\uFEFF"), field_size_limit: MAX_FIELD_BYTES)
  rescue CSV::MalformedCSVError
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_csv')
  end

  def parse(csv, mapping)
    source = csv.shift
    columns = mapping ? mapped_columns(mapping_headers(source), mapping) : template_columns(source)

    csv.each.with_index(2).filter_map do |values, number|
      raise Plugent::RequestError.new(:content_too_large, 'csv_limit') if number > MAX_ROWS + 1
      next if values.all?(&:blank?)

      parse_row(values, number, columns, source.size)
    end
  end

  def template_columns(source)
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_csv_headers') unless source == @headers

    @headers.each_with_index.to_h
  end

  def mapping_headers(source)
    source = Array(source)
    headers = source.map { |header| header.to_s.strip }
    normalized = headers.map { |header| header.unicode_normalize(:nfkc).squish.downcase }
    return headers if valid_mapping_headers?(source, normalized)

    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_csv_mapping_headers')
  end

  def valid_mapping_headers?(source, normalized)
    source.size.between?(1, MAX_MAPPED_COLUMNS) &&
      source.all? { |header| header.to_s.bytesize <= MAX_FIELD_BYTES } &&
      normalized.none?(&:blank?) && normalized.uniq == normalized
  end

  def destinations
    @headers - ['image_reference']
  end

  def mapped_columns(headers, mapping)
    sources = headers.each_with_index.to_h
    invalid = mapping.keys - destinations
    invalid |= REQUIRED_DESTINATIONS - mapping.keys
    invalid |= mapping.filter_map { |field, header| field unless sources.key?(header) }
    invalid |= mapping.keys if mapping.values.uniq != mapping.values
    raise Plugent::RequestError.new(:unprocessable_entity, 'invalid_csv_mapping', invalid & destinations) if invalid.any?

    mapping.transform_values { |header| sources.fetch(header) }
  end

  def parse_row(values, number, columns, source_width)
    unless valid_row_shape?(values, source_width)
      note(number, 'row', 'invalid_row')
      return
    end

    fields = @headers.index_with { |header| columns.key?(header) ? values[columns.fetch(header)].to_s.strip : '' }
    errors, attributes = validate_row(fields)
    errors.each { |field, code| note(number, field, code) }
    return if errors.any?

    note(number, 'image_reference', 'image_missing', warning: true) if @template.fetch(:kind) == 'product'
    [number, attributes]
  end

  def valid_row_shape?(values, source_width)
    values.size == source_width && values.all? { |value| value.to_s.bytesize <= MAX_FIELD_BYTES }
  end

  def validate_row(fields)
    money = numeric_text(fields.fetch('price_bdt'))
    stock = numeric_text(fields.fetch('stock'))
    info = template_fields(fields)
    item = Plugent::CatalogueItem.new(
      account: @account, kind: @template.fetch(:kind), name: fields.fetch('name'), sku: fields.fetch('sku'),
      price_mode: fields.fetch('price_mode'), price_bdt: money.presence, stock: stock.presence, custom_fields: info
    )
    item.valid?
    errors = row_errors(item, fields, money, stock, info)
    [errors, item.slice(:kind, :name, :sku, :normalized_sku, :price_mode, :stock, :custom_fields).merge('price_bdt' => money.presence)]
  end

  def row_errors(item, fields, money, stock, info)
    errors = item.errors.attribute_names.map { |field| [field.to_s, 'invalid_value'] }
    errors.concat(numeric_errors(money, stock))
    errors << %w[image_reference image_not_supported] if fields.fetch('image_reference').present?
    info.each { |field, value| errors << [field, 'invalid_value'] if value.nil? }
    errors.uniq
  end

  def numeric_errors(money, stock)
    errors = []
    errors << %w[price_bdt invalid_value] if money.present? && !Plugent::Money.valid?(money)
    errors << %w[stock invalid_value] if stock.present? && !INTEGER.match?(stock)
    errors
  end

  def template_fields(fields)
    fields.slice(*@template.fetch(:fields)).compact_blank.to_h do |field, value|
      [field, typed_value(field, value)]
    end
  end

  def typed_value(field, value)
    range = Plugent::Templates::INTEGER_FIELDS[field]
    return value if !range && value.length <= 500
    return unless range

    numeric = numeric_text(value)
    numeric.to_i if INTEGER.match?(numeric) && range.cover?(numeric.to_i)
  end

  def numeric_text(value)
    value.tr(BENGALI_DIGITS, ASCII_DIGITS)
  end

  def skip_conflicting_skus(parsed)
    proposed = parsed.filter_map { |_number, attrs| attrs['normalized_sku'] }
    existing = Plugent::CatalogueItem.where(account_id: @account.id, normalized_sku: proposed).pluck(:normalized_sku).to_set
    parsed.filter_map do |number, attrs|
      sku = attrs.delete('normalized_sku')
      if sku && !existing.add?(sku)
        note(number, 'sku', 'duplicate_sku')
        next
      end

      [number, attrs]
    end
  end

  def note(row, field, code, warning: false)
    @notes << { row: row, field: field, code: code, warning: warning }
  end
end
