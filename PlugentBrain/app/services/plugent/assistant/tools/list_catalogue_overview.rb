# frozen_string_literal: true

class Plugent::Assistant::Tools::ListCatalogueOverview
  SCHEMA = { type: 'object', properties: {}, required: [] }.freeze
  LIMIT = 8

  def call(arguments:, context:)
    context.with_read_access do |account|
      source = Plugent::Facts.source
      items = source::CatalogueItem.visible_to_assistant(account.id)
      categories = items.where.not(category: [nil, '']).distinct.order(:category).limit(LIMIT + 1).pluck(:category)
      fields = source::ShopField.where(account_id: account.id, publication: 'published').order(:id).limit(LIMIT + 1).to_a
      {
        ok: true,
        data: {
          kinds: items.distinct.order(:kind).limit(2).pluck(:kind),
          categories: categories.first(LIMIT).map { |category| category.truncate(80) },
          fields: fields.first(LIMIT).map { |field| public_field(field) },
          variant_fields: Plugent::CatalogueFields::PUBLIC_VARIANT_OPTIONS,
          truncated: categories.size > LIMIT || fields.size > LIMIT
        },
        sources: []
      }
    end
  end

  private

  def public_field(field)
    { key: field.storage_key, label: field.definition['label'].to_s.truncate(80),
      unit: field.definition['unit'].to_s.truncate(24).presence }
  end
end
