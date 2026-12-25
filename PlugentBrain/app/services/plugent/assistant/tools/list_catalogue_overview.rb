# frozen_string_literal: true

class Plugent::Assistant::Tools::ListCatalogueOverview
  SCHEMA = { type: 'object', properties: { page: { type: 'integer', minimum: 1, maximum: 10_000 } }, required: [] }.freeze
  LIMIT = 8

  def initialize(agentic: false)
    @agentic = agentic
  end

  def call(arguments:, context:)
    context.with_read_access do |account|
      page = arguments.fetch('page', 1)
      offset = (page - 1) * LIMIT
      source = Plugent::Facts.source
      items = source::CatalogueItem.visible_to_assistant(account.id)
      categories = items.where.not(category: [nil, '']).distinct.order(:category).offset(offset).limit(LIMIT + 1).pluck(:category)
      fields = source::ShopField.where(account_id: account.id, publication: 'published').order(:id).offset(offset).limit(LIMIT + 1).to_a
      options = if @agentic
                  fields.first(LIMIT).select { |field| field.definition['kind'] == 'axis' && field.definition['uses'].include?('filter') }.map(&:storage_key)
                else
                  Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS
                end
      more = categories.size > LIMIT || fields.size > LIMIT
      {
        ok: true,
        data: {
          kinds: items.distinct.order(:kind).limit(2).pluck(:kind),
          categories: categories.first(LIMIT).map { |category| category.truncate(80) },
          fields: fields.first(LIMIT).map { |field| public_field(field) },
          variant_fields: options,
          truncated: more, next_page: (page + 1 if more)
        }.compact,
        sources: []
      }
    end
  end

  private

  def public_field(field)
    definition = field.definition
    data = { key: field.storage_key, label: definition['label'].to_s.truncate(80), unit: definition['unit'].to_s.truncate(24).presence }
    return data unless @agentic

    data[:filter_as] = 'attributes' if definition['kind'] == 'attribute' && definition['uses'].include?('display')
    data[:filter_as] = 'variant_options' if definition['kind'] == 'axis' && definition['uses'].include?('filter')
    data
  end
end
