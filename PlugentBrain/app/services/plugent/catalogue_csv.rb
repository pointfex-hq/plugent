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
    @mapping = Plugent::ImportFieldMapping.new(account, @headers)
    @bad_groups = Set.new
  end

  def mapping_options(bytes)
    read_csv(bytes) do |csv|
      @mapping.inspect_columns(mapping_headers(csv.shift), csv.shift || [])
    end
  end

  def preview(bytes, mapping: nil, update_existing: false)
    @updates = Plugent::ImportUpdates.new(@account) if update_existing
    parsed = read_csv(bytes) { |csv| parse(csv, mapping) }
    grouped = Plugent::ImportVariantRows.group(parsed, @bad_groups) { |number| note(number, 'parent_ref', 'group_conflict') }
    eligible = skip_conflicting_skus(grouped)
    accepted = eligible.map do |number, attrs|
      { row: number, name: attrs['name'], sku: attrs['sku'], values: attrs.deep_dup }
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
    columns = mapping ? @mapping.resolve(mapping_headers(source), mapping, updates: !!@updates) : template_columns(source)

    csv.each.with_index(2).filter_map do |values, number|
      raise Plugent::RequestError.new(:content_too_large, 'csv_limit') if number > MAX_ROWS + 1
      next if values.all?(&:blank?)

      parse_row(values, number, columns, source.size)
    end
  end

  def template_columns(source)
    return source.each_with_index.to_h if source == %w[name sku kind category price_mode price_bdt stock]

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

  def parse_row(values, number, columns, source_width)
    unless valid_row_shape?(values, source_width)
      invalidate_group(values, columns)
      note(number, 'row', 'invalid_row')
      return
    end

    fields = @mapping.extract(values, columns)
    existing = @updates&.resolve(fields, columns)
    errors, attributes = validate_row(fields)
    @updates.prepare(existing, attributes) if existing && errors.empty?
    errors.each { |field, code| note(number, field, code) }
    if errors.any?
      @bad_groups << fields['parent_ref']
      return
    end

    note(number, 'image_reference', 'image_missing', warning: true) if attributes['kind'] == 'product'
    [number, attributes]
  rescue ArgumentError
    invalidate_group(values, columns)
    note(number, 'row', 'invalid_value')
    nil
  end

  def invalidate_group(values, columns)
    @bad_groups << values[columns['parent_ref']].to_s.strip if columns.key?('parent_ref')
  end

  def valid_row_shape?(values, source_width)
    values.size == source_width && values.all? { |value| value.to_s.bytesize <= MAX_FIELD_BYTES }
  end

  def validate_row(fields)
    money = Plugent::ImportFieldMapping.price(fields.fetch('price_bdt'))
    stock = numeric_text(fields.fetch('stock'))
    info = template_fields(fields)
    item = build_item(fields, info, money, stock)
    options = @mapping.apply!(item, fields)
    item.valid?
    errors = row_errors(item, fields, money, stock, info)
    [errors, staged_attributes(item, money, fields, options)]
  end

  def build_item(fields, info, money, stock)
    Plugent::CatalogueItem.new(
      account: @account, kind: fields['kind'].presence || @template.fetch(:kind), name: fields.fetch('name'), sku: fields.fetch('sku'),
      category: fields['category'].presence,
      price_mode: fields.fetch('price_mode'), price_bdt: money.presence, stock: stock.presence, custom_fields: info
    )
  end

  def staged_attributes(item, money, fields, options)
    attrs = item.slice(:kind, :name, :sku, :normalized_sku, :price_mode, :stock, :custom_fields)
    attrs['price_bdt'] = money.presence
    attrs['category'] = item.category if item.category
    attrs['parent_ref'] = fields['parent_ref'] if fields['parent_ref'].present?
    attrs['variant'] = variant_attributes(fields, options) if options.any?
    raise ArgumentError if options.empty? && fields.values_at('parent_ref', 'variant_price_bdt', 'variant_stock').any?(&:present?)

    attrs
  end

  def variant_attributes(fields, options)
    raise ArgumentError if fields['parent_ref'].blank?

    price = Plugent::ImportFieldMapping.price(fields['variant_price_bdt'].to_s)
    stock = numeric_text(fields['variant_stock'].to_s)
    raise ArgumentError if numeric_errors(price, stock).any? || stock.to_i > 2_147_483_647

    { 'options' => options, 'price_bdt' => price.presence, 'stock' => stock.presence&.to_i }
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
    errors << %w[price_bdt invalid_value] if money.present? && (!Plugent::Money.valid?(money) || BigDecimal(money).zero?)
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
    return Plugent::FieldValue.decode('text', value) if !range && value.length <= 500
    return unless range

    numeric = numeric_text(value)
    Plugent::FieldValue.decode('integer', numeric) if INTEGER.match?(numeric) && range.cover?(numeric.to_i)
  end

  def numeric_text(value)
    value.tr(BENGALI_DIGITS, ASCII_DIGITS)
  end

  def skip_conflicting_skus(parsed)
    proposed = parsed.filter_map { |_number, attrs| attrs['normalized_sku'] unless attrs['update'] }
    check = Plugent::ImportSkuCheck.new(@account, proposed)
    parsed.filter_map do |number, attrs|
      if attrs['update']
        if @updates.duplicate?(attrs)
          note(number, 'sku', 'duplicate_sku')
          next
        end
        if @updates.unchanged?(attrs)
          note(number, 'sku', 'unchanged', item_id: attrs.dig('update', 'id'))
          next
        end
        @updates.variants!(attrs)
        attrs.delete('normalized_sku')
        next [number, attrs]
      end
      code, item_id = check.classify(attrs)
      if code
        attrs.fetch('source_rows', [number]).each do |source|
          note(source, 'sku', code, item_id: item_id)
        end
        next
      end

      [number, attrs]
    end
  end

  def note(row, field, code, warning: false, item_id: nil)
    @notes << { row: row, field: field, code: code, warning: warning, item_id: item_id }.compact
  end
end
