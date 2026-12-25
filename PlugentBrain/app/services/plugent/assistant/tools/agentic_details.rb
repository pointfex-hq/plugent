# frozen_string_literal: true

# The model interprets buyer language. A filter is a conjunction on a single
# published row, independent of the seller's choice of option names.
class Plugent::Assistant::Tools::AgenticDetails < Plugent::Assistant::Tools::GetProductDetails
  PAIRS = Plugent::Assistant::Tools::SearchCatalogue::SCHEMA.dig(:properties, :variant_options)
  SCHEMA = { type: 'object', required: [], properties: Plugent::Assistant::Tools::GetProductDetails::SCHEMA.fetch(:properties).except(:variant_query).merge(
    fields: Plugent::Assistant::Tools::GetProductDetails::SCHEMA.dig(:properties, :fields).deep_merge(
      items: { maxLength: Plugent::CatalogueFields::DISPLAY_LABEL_LIMIT }
    ),
    variant_id: { type: 'integer', minimum: 1 }, variant_options: PAIRS.merge(minItems: 1)
  ) }.freeze

  # Alternatives describe separate published rows, never a substitution.
  def self.alternatives(rows, except_id: nil)
    choices = rows.filter_map do |row|
      next unless row[:stock]&.positive? && row[:id] != except_id

      row.slice(:id, :options)
    end
    shown = choices.first(4)
    shown.pop while shown.any? && JSON.generate(shown).bytesize > 480
    { in_stock_options: shown, more_options: shown.size < choices.size }
  end

  private

  def recover_fields?
    true
  end

  def variant_filter(arguments)
    arguments.slice('variant_id', 'variant_options').presence
  end

  def build_response(item, rows, arguments, variant_query:)
    if variant_query && variant_query['variant_options']
      return { ok: false, error: 'empty_options', message: 'Omit variant_options to read all options.' } if variant_query['variant_options'].empty?


      keys = rows.flat_map { |row| row[:options].keys }.uniq
      definitions = Plugent::CatalogueFields.published_definitions(item, keys.grep(/\Af_[a-f0-9]{32}\z/))
      pairs = variant_query['variant_options'].map do |pair|
        field = Matching.normalize(pair.fetch('field'))
        matches = keys.select do |key|
          definition = definitions[key]&.definition
          if definition
            definition['kind'] == 'axis' && definition['uses'].include?('filter') &&
              [key, Matching.normalize(definition['label'])].include?(field)
          else
            !key.start_with?('f_') && key == field
          end
        end
        return { ok: false, error: 'unknown_option', message: 'Read the item without filters and use its available option keys.' } unless matches.one?

        pair.merge('field' => matches.first)
      end
      variant_query = variant_query.merge('variant_options' => pairs)
    end
    result = super(item, rows, arguments, variant_query: variant_query)
    detail = result.dig(:data, :item)
    return result unless detail

    if variant_query && rows.any? && detail[:matched_variants].zero?
      detail.merge!(status: 'no_matching_variant', **self.class.alternatives(rows))
      detail[:available_stock] = 0 unless variant_query['variant_id']
    elsif detail[:matched_variants] == 1 && detail[:variants].first&.dig(:stock) == 0
      detail.merge!(status: 'out_of_stock', available_stock: 0, **self.class.alternatives(rows))
    elsif detail[:total_variants].zero? && detail[:stock] == 0
      detail.merge!(status: 'out_of_stock', available_stock: 0)
    end
    result
  end

  def select_variants(rows, filters)
    return rows unless filters

    pairs = Array(filters['variant_options'])
    rows.select do |row|
      next false if filters['variant_id'] && row[:id] != filters['variant_id']

      pairs.all? do |pair|
        key = Matching.normalize(pair.fetch('field'))
        value = Matching.normalize(pair.fetch('value'))
        value.present? && row[:options].key?(key) && Matching.normalize(row[:options][key]) == value
      end
    end
  end
end
