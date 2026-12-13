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
    raise Plugent::RequestError.new(:conflict, 'select_template') unless key

    [key, Plugent::Templates.fetch(key)]
  end

  def inspect_headers(bytes)
    key, definition = template
    Plugent::CatalogueCsv.new(@account, definition).mapping_options(bytes).merge(template_key: key, template_version: definition.fetch(:version))
  end

  def preview(bytes, mapping: nil)
    key, definition = template
    parsed = Plugent::CatalogueCsv.new(@account, definition).preview(bytes, mapping: mapping)
    trim_expired_payloads
    entry = previews.create!(
      template_key: key, template_version: definition.fetch(:version), file_digest: Digest::SHA256.hexdigest(bytes),
      rows: parsed.fetch(:rows), accepted: parsed.fetch(:accepted), notes: parsed.fetch(:notes), expires_at: PREVIEW_WINDOW.from_now
    )
    Plugent::ShopContext.mark_data_started!(@account)
    summary(entry)
  end

  def pending(id)
    entry = find_preview!(previews, id)
    return { result: replay(entry) } if entry.result
    raise Plugent::RequestError.new(:gone, 'preview_expired') if entry.expires_at <= Time.current

    summary(entry)
  end

  def confirm(id)
    entry = find_preview!(previews.lock, id)
    return replay(entry) if entry.result

    validate_confirmation!(entry)
    write_items!(entry)
  rescue ActiveRecord::RecordNotUnique
    raise Plugent::RequestError.new(:conflict, 'import_conflict')
  end

  private

  def find_preview!(scope, id)
    scope.find_by(id: id) || raise(Plugent::RequestError.new(:not_found, 'record_not_found'))
  end

  def summary(entry)
    { preview_id: entry.id, valid_count: entry.rows.size, accepted: entry.accepted, notes: entry.notes, expires_at: entry.expires_at }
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

  def write_items!(entry)
    items = silence_item_write_logs do
      entry.rows.map { |attrs| Plugent::CatalogueItem.create!(attrs.merge('account' => @account)) }
    end
    result = { 'preview_id' => entry.id, 'created_count' => items.size, 'item_ids' => items.map(&:id) }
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
