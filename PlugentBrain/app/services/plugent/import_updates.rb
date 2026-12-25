# frozen_string_literal: true

# Only the review step may resolve a CSV SKU. Confirmation consumes the bound
# record IDs and revisions, never IDs or replacement values from the request.
class Plugent::ImportUpdates
  CORE = %w[name kind category price_mode price_bdt stock].freeze

  def initialize(account)
    @account = account
    @items = {}
    @seen = Set.new
    @duplicates = Set.new
  end

  def resolve(fields, columns)
    key = fields['sku'].presence&.unicode_normalize(:nfkc)&.downcase
    return unless key

    item = @items[key] ||= Plugent::CatalogueItem.find_by(account_id: @account.id, normalized_sku: key)
    return unless item
    raise ArgumentError if item.status == 'archived'

    identity = [item.id, fields['parent_ref'].presence]
    @duplicates.add(item.id) if !@seen.add?(identity) && identity.last.nil?
    fields['sku'] = item.sku
    fields['price_mode'] = item.price_mode unless columns.key?('price_mode')
    CORE.each do |field|
      next if fields[field].present?
      next if field == 'price_bdt' && fields['price_mode'] == 'quote'

      fields[field] = field == 'price_bdt' ? item.price_bdt&.to_s('F').to_s : item[field].to_s
    end
    item
  end

  def prepare(item, attrs)
    before = item.owner_fields
    fields = before.merge(attrs['custom_fields'])
    raise ArgumentError if fields.size > Plugent::CatalogueFields::MAX_DETAILS

    attrs['custom_fields'] = fields
    changed = fields.keys.select { |key| fields[key] != before[key] }
    attrs['update'] = { 'id' => item.id, 'revision' => item.revision,
                        'changed_fields' => changed, 'before' => item.slice(*CORE).merge('custom_fields' => before) }
    return unless attrs['variant']

    variant = attrs['variant']
    current = item_variants(item.id).find { |v| v.owner_options == variant['options'] }
    raise ArgumentError unless current

    variant['id'] = current.id
    variant['revision'] = current.revision
    variant['before'] = current.slice(:price_bdt, :stock)
    variant['price_bdt'] ||= current.price_bdt&.to_s('F')
    variant['stock'] ||= current.stock
  end

  def duplicate?(attrs)
    id = attrs.dig('update', 'id')
    @duplicates.include?(id) || @seen.count { |item_id, _| item_id == id } > 1
  end

  def variants!(attrs)
    attrs['update']['variants'] = item_variants(attrs.dig('update', 'id')).map { |v| [v.id, v.revision] }
  end

  def unchanged?(attrs)
    old = attrs.dig('update', 'before')
    CORE.all? { |key| same_value?(old, attrs, key) } && attrs.dig('update', 'changed_fields').empty? &&
      attrs.fetch('variants', []).all? { |row| %w[price_bdt stock].all? { |key| same_value?(row['before'], row, key) } }
  end

  def apply!(attrs)
    update = attrs.fetch('update')
    item = Plugent::CatalogueItem.lock.find_by(account_id: @account.id, id: update['id'], revision: update['revision'])
    conflict! unless item && item.status != 'archived'
    variants = item_variants(item.id).lock.to_a
    conflict! unless variants.map { |v| [v.id, v.revision] } == update['variants']

    changes = attrs.slice(*CORE)
    changes['custom_fields'] = attrs['custom_fields'] unless attrs['custom_fields'] == update.dig('before', 'custom_fields')
    # Only explicitly changed values were reviewed. Omitted private values must stay private.
    item.reviewed_keys = update.fetch('changed_fields')
    item.update!(changes.merge(revision: item.revision + 1))
    attrs.fetch('variants', []).each do |row|
      variant = variants.find { |v| v.id == row['id'] }
      conflict! unless variant && variant.owner_options == row['options']

      variant.update!(row.slice('stock', 'price_bdt').merge(revision: variant.revision + 1))
    end
    item
  end

  private

  def same_value?(before, after, key)
    return before[key] == after[key] unless key == 'price_bdt' && after[key]

    before[key] == BigDecimal(after[key])
  end

  def item_variants(id)
    Plugent::CatalogueVariant.where(account_id: @account.id, catalogue_item_id: id).order(:id)
  end

  def conflict!
    raise Plugent::RequestError.new(:conflict, 'import_conflict')
  end
end
