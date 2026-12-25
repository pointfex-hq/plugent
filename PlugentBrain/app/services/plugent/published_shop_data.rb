# frozen_string_literal: true

# The Owner preview reads the same live catalogue and knowledge scopes as buyer tools.
class Plugent::PublishedShopData
  PAGE_SIZE = 50

  def initialize(account_id)
    @account_id = account_id
  end

  def preview(**options)
    Plugent::Facts.published { render_page(**options) }
  end

  def published_item(id)
    Plugent::Facts.published do
      row = Plugent::Facts.source::CatalogueItem.visible_to_assistant(@account_id).find_by(id: id)
      public_item(row) if row
    end
  end

  def render_page(item_cursor: 0, knowledge_cursor: 0, offset: 0)
    items, next_item = page(Plugent::Facts.source::CatalogueItem.visible_to_assistant(@account_id).offset(offset), item_cursor)
    entries, next_knowledge = page(knowledge_scope.offset(offset), knowledge_cursor)
    delivery = delivery_preview
    {
      published: {
        items: items.map { |item| public_item(item) },
        knowledge: entries.map { |entry| public_knowledge(entry) },
        delivery: delivery[:facts]
      },
      owner: owner_summary(delivery[:gaps]),
      publication_version: Plugent::PublicationVersion.find_by(account_id: @account_id)&.version || 0,
      meta: { next_item_cursor: next_item, next_knowledge_cursor: next_knowledge }
    }
  end

  private

  def knowledge_scope
    source = Plugent::Facts.source
    parents = source::CatalogueItem.visible_to_assistant(@account_id).select(:id)
    rows = source::KnowledgeEntry.where(account_id: @account_id)
    rows = rows.where(catalogue_item_id: nil).or(rows.where(catalogue_item_id: parents))
    Plugent::KnowledgeScope.current(rows).or(Plugent::KnowledgeScope.current(rows, variant_id: :any))
  end

  def page(scope, cursor)
    rows = scope.where('id > ?', cursor).order(:id).limit(PAGE_SIZE + 1).to_a
    selected = rows.first(PAGE_SIZE)
    [selected, rows.size > PAGE_SIZE ? selected.last.id.to_s : nil]
  end

  def public_item(item)
    variants = Plugent::Facts.source::CatalogueVariant.where(account_id: @account_id, catalogue_item_id: item.id).order(:id)
    choices = variants.filter_map { |variant| public_variant(variant) }
    price, stock = [item.price_bdt, item.stock] if variants.empty? || choices.any?
    {
      id: item.id, revision: item.revision, kind: item.kind, name: item.name, sku: item.sku,
      description: item.description, category: item.category, price_mode: item.price_mode,
      price_bdt: (Plugent::Money.format(price) if price),
      stock_state: Plugent::Assistant::Tools::TextMatching.stock_state(stock),
      fields: public_fields(item), variants: choices,
      missing: [('stock' if item.kind == 'product' && stock.nil?), ('price' if item.price_mode == 'fixed' && price.nil?)].compact
    }
  end

  def public_variant(variant)
    options = Plugent::CatalogueFields.public_variant_options(variant.options)
    labels = options.filter_map do |key, value|
      if key.start_with?('f_')
        field = Plugent::Facts.source::ShopField.find_by(account_id: @account_id, storage_key: key, publication: 'published')
        next unless field

        { label: field.definition['label'], value: value }
      else
        { label: key.humanize, value: value }
      end
    end
    return if labels.empty?

    { id: variant.id, revision: variant.revision, options: labels,
      price_bdt: (Plugent::Money.format(variant.price_bdt) if variant.price_bdt),
      stock_state: Plugent::Assistant::Tools::TextMatching.stock_state(variant.stock) }
  end

  def public_fields(item)
    fields = Plugent::CatalogueFields.public_item_fields(item)
    definitions = Plugent::Facts.source::ShopField.where(account_id: @account_id, storage_key: fields.keys, publication: 'published')
                                    .index_by(&:storage_key)
    fields.map { |key, value| { label: definitions[key]&.definition&.fetch('label', nil) || key.humanize, value: value } }
  end

  def public_knowledge(entry)
    {
      id: entry.id, revision: entry.revision, kind: entry.kind, title: entry.title,
      body: entry.body, category: entry.category, catalogue_item_id: entry.catalogue_item_id,
      variant_id: entry.variant_id, topic_id: entry.topic_id, conditions: entry.conditions, exceptions: entry.exceptions,
      starts_at: entry.starts_at&.iso8601, expires_at: entry.expires_at&.iso8601
    }
  end

  def delivery_preview
    return { facts: nil, gaps: [] } if Plugent::Assistant::DeliveryPolicyEligibility.qualifying_policies?(account_id: @account_id)

    setting = Plugent::Facts.source::BusinessSetting.find_by(account_id: @account_id)
    return { facts: nil, gaps: ['general'] } unless setting
    return { facts: nil, gaps: [] } if setting.fulfillment_method == 'pickup'

    fees = delivery_fees(setting)
    facts = if fees.any?
              { revision: setting.revision, mode: setting.delivery_mode,
                fees: fees.transform_values { |amount| Plugent::Money.format(amount) } }
            end
    { facts: facts, gaps: delivery_fee_gaps(setting, fees) }
  end

  def delivery_fees(setting)
    case setting.delivery_mode
    when 'flat'
      setting.flat_fee_known? ? { 'general' => setting.delivery_fee_bdt } : {}
    when 'zoned'
      %w[inside_dhaka outside_dhaka].index_with do |area|
        setting.public_send("delivery_fee_#{area}_bdt")
      end.compact
    else
      {}
    end
  end

  def delivery_fee_gaps(setting, fees)
    case setting.delivery_mode
    when 'flat' then fees.empty? ? ['general'] : []
    when 'zoned' then %w[inside_dhaka outside_dhaka] - fees.keys
    else ['general']
    end
  end

  def owner_summary(delivery_fee_gaps)
    public_knowledge = knowledge_scope
    {
      hidden_item_count: Plugent::CatalogueItem.where(account_id: @account_id, status: 'hidden').count,
      unpublished_knowledge_count: Plugent::KnowledgeEntry.where(account_id: @account_id)
                                                          .where('active = ? OR private_entry = ?', false, true).count,
      unavailable_knowledge_count: Plugent::KnowledgeEntry.where(account_id: @account_id, active: true, private_entry: false).count -
        public_knowledge.count,
      gaps: Plugent::KnowledgeGap.open.where(account_id: @account_id).order(:id).limit(PAGE_SIZE).pluck(:topic),
      delivery_fee_gaps: delivery_fee_gaps,
      meaning_search: Plugent::SearchIndex.status(@account_id)
    }
  end
end
