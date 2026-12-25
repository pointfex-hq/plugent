# frozen_string_literal: true

class Plugent::CatalogueImport
  PREVIEW_WINDOW = 30.minutes
  REPLAY_WINDOW = 7.days

  def initialize(account, actor)
    @account = account
    @actor = actor
  end

  def template
    key = Plugent::SetupProfile.find_by(account_id: @account.id)&.template_key
    key ||= 'blank'

    [key, Plugent::Templates.fetch(key)]
  end

  def inspect_headers(bytes)
    key, definition = template
    Plugent::CatalogueCsv.new(@account, definition).mapping_options(bytes).merge(
      template_key: key, template_version: definition.fetch(:version),
      limits: { bytes: Plugent::CatalogueCsv::MAX_BYTES, rows: Plugent::CatalogueCsv::MAX_ROWS,
                columns: Plugent::CatalogueCsv::MAX_MAPPED_COLUMNS, cell_bytes: Plugent::CatalogueCsv::MAX_FIELD_BYTES,
                details: Plugent::CatalogueFields::MAX_DETAILS }
    )
  end

  def preview(bytes, mapping: nil, update_existing: false)
    key, definition = template
    parsed = Plugent::CatalogueCsv.new(@account, definition).preview(bytes, mapping: mapping, update_existing: update_existing)
    trim_expired_payloads
    digest = Digest::SHA256.hexdigest(bytes)
    rows = parsed.fetch(:rows)
    revision = Digest::SHA256.hexdigest(mapping.to_json)
    rows.first['_binding'] = { 'mapping' => revision, 'digest' => binding_digest(digest, revision, rows, parsed.fetch(:accepted)) } if rows.any?
    supersede_pending
    entry = previews.create!(
      template_key: key, template_version: definition.fetch(:version), file_digest: digest,
      rows: parsed.fetch(:rows), accepted: parsed.fetch(:accepted), notes: parsed.fetch(:notes), expires_at: PREVIEW_WINDOW.from_now
    )
    Plugent::ShopContext.mark_data_started!(@account)
    summary(entry)
  end

  def pending(id)
    entry = find_preview!(previews, id)
    return { result: replay(entry) } if entry.result
    raise Plugent::RequestError.new(:gone, 'preview_expired') if entry.expires_at <= Time.current

    verified_rows(entry) if entry.rows.any?
    summary(entry)
  end

  def confirm(id, visible_rows: [], update_rows: [], create_rows: nil)
    entry = find_preview!(previews.lock, id)
    return replay(entry) if entry.result

    validate_confirmation!(entry)
    write_items!(entry, visible_rows, update_rows, create_rows)
  rescue ActiveRecord::RecordNotUnique
    raise Plugent::RequestError.new(:conflict, 'import_conflict')
  end

  private

  def find_preview!(scope, id)
    scope.find_by(id: id) || raise(Plugent::RequestError.new(:not_found, 'record_not_found'))
  end

  def summary(entry)
    definitions = Plugent::ShopField.where(account_id: @account.id).to_h do |field|
      [field.storage_key, field.definition.slice('label', 'unit', 'kind').merge('publication' => field.publication)]
    end
    { preview_id: entry.id, valid_count: entry.rows.size, accepted: entry.accepted, notes: entry.notes,
      definitions: definitions, expires_at: entry.expires_at, customer_view: [], status: 'hidden' }
  end

  def previews
    Plugent::ImportPreview.where(account_id: @account.id, initiator_id: @actor.id)
  end

  def trim_expired_payloads
    now = Time.current
    # Retain the IDs as tombstones while trimming private payloads from expired previews.
    previews.where(result: nil, expires_at: ..now, payload_trimmed_at: nil).limit(25).each do |entry|
      entry.update!(rows: [], accepted: [], notes: [], payload_trimmed_at: now)
    end
  end

  def replay(entry)
    raise Plugent::RequestError.new(:gone, 'preview_expired') if entry.replay_until <= Time.current

    entry.result
  end

  def validate_confirmation!(entry)
    raise Plugent::RequestError.new(:gone, 'preview_expired') if entry.expires_at <= Time.current

    key, definition = template
    unless entry.template_key == key && entry.template_version == definition.fetch(:version)
      raise Plugent::RequestError.new(:conflict, 'import_conflict')
    end
    raise Plugent::RequestError.new(:unprocessable_entity, 'no_valid_rows') if entry.rows.empty?
  end

  def binding_digest(digest, mapping, rows, accepted)
    fields = Plugent::ShopField.where(account_id: @account.id).order(:id).pluck(:id, :revision)
    data = [3, @account.id, @actor.id, digest, mapping, fields, rows, accepted]
    Digest::SHA256.hexdigest(canonical(data).to_json)
  end

  def canonical(value)
    case value
    when Hash then value.sort.to_h.transform_values { |entry| canonical(entry) }
    when Array then value.map { |entry| canonical(entry) }
    else value
    end
  end

  # The shop write lock serializes preview and confirm. An edited upload has a new digest.
  def supersede_pending
    previews.where(result: nil, payload_trimmed_at: nil).where(Plugent::ImportPreview.arel_table[:expires_at].gt(Time.current)).find_each do |prior|
      prior.update!(expires_at: Time.current, rows: [], notes: [], accepted: [], payload_trimmed_at: Time.current)
    end
  end

  def verified_rows(entry)
    rows = entry.rows.deep_dup
    binding = rows.first.delete('_binding')
    return rows if binding && binding['digest'] == binding_digest(entry.file_digest, binding['mapping'], rows, entry.accepted)

    raise Plugent::RequestError.new(:conflict, 'import_conflict')
  end

  def write_row!(attributes, visible:)
    attributes.delete('source_rows')
    variants = attributes.delete('variants') || []
    item = Plugent::CatalogueItem.create!(attributes.merge('account' => @account, 'status' => (visible ? 'visible' : 'hidden')))
    variants.each { |row| Plugent::CatalogueVariant.create!(row.merge('account' => @account, 'catalogue_item' => item)) }
    item
  end

  def write_items!(entry, visible_rows, update_rows, create_rows)
    rows = verified_rows(entry)
    numbers = entry.accepted.pluck('row')
    updates = rows.zip(numbers).filter_map { |attrs, number| number if attrs['update'] }
    eligible = numbers - updates
    create_rows ||= eligible
    unless (create_rows - eligible).empty? && (visible_rows - create_rows).empty? && (update_rows - updates).empty? &&
           (create_rows.any? || update_rows.any?)
      raise Plugent::RequestError.new(:conflict, 'import_conflict')
    end
    updater = Plugent::ImportUpdates.new(@account)

    selected = visible_rows.to_set
    items = silence_item_write_logs do
      rows.zip(numbers).filter_map do |attrs, number|
        next write_row!(attrs, visible: selected.include?(number)) if create_rows.include?(number)

        updater.apply!(attrs) if update_rows.include?(number)
      end
    end
    result = { 'preview_id' => entry.id, 'created_count' => items.size - update_rows.size, 'item_ids' => items.map(&:id) }
    result['updated_count'] = update_rows.size if updates.any?
    entry.update!(result: result, rows: [], accepted: [], notes: [], replay_until: REPLAY_WINDOW.from_now)
    result
  end

  def silence_item_write_logs(&)
    logger = Plugent::CatalogueItem.logger
    return yield unless logger.respond_to?(:silence)

    # Keep confirmed seller CSV values out of SQL debug logs while preserving surrounding transaction diagnostics.
    logger.silence(Logger::INFO, &)
  end
end
