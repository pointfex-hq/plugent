# frozen_string_literal: true

class Api::V1::Accounts::Plugent::KnowledgeController < Api::V1::Accounts::Plugent::BaseController
  FIELDS = %w[kind title body active private_entry timed_offer expires_at category catalogue_item_id aliases].freeze
  PAGE_SIZE = 50
  REVIEW_DECISIONS = {
    'publish' => { 'active' => true, 'private_entry' => false }.freeze,
    'private' => { 'active' => false, 'private_entry' => true }.freeze,
    'inactive' => { 'active' => false }.freeze
  }.freeze

  def index
    cursor = params[:cursor]
    invalid!('cursor') if cursor && (!cursor.is_a?(String) || !/\A[0-9]{1,18}\z/.match?(cursor))

    payload = with_shop do |account|
      rows = ::Plugent::KnowledgeEntry.where(account_id: account.id, id: (cursor.to_i + 1)..).order(:id).limit(PAGE_SIZE + 1).to_a
      page = rows.first(PAGE_SIZE)
      next_cursor = page.last.id.to_s if rows.size > PAGE_SIZE
      { data: serialize_entries(page, account.id), meta: { next_cursor: next_cursor } }
    end
    render json: payload
  end

  def gaps
    include_dismissed = params[:include_dismissed] == 'true'
    rows = with_shop do |account|
      scope = ::Plugent::KnowledgeGap.where(account_id: account.id)
      scope = scope.open unless include_dismissed
      scope.order(:id).to_a
    end
    fields = include_dismissed ? %i[id topic dismissed_at created_at] : %i[id topic created_at]
    render json: { data: rows.as_json(only: fields) }
  end

  def dismiss_gap
    with_shop(write: true) do |account|
      gap = ::Plugent::KnowledgeGap.find_by(id: params[:id], account_id: account.id) || missing_resource!
      gap.update!(dismissed_at: Time.current)
    end
    head :no_content
  end

  def reopen_gap
    row = with_shop(write: true) do |account|
      gap = ::Plugent::KnowledgeGap.find_by(id: params[:id], account_id: account.id) || missing_resource!
      gap.update!(dismissed_at: nil)
      gap
    end
    render json: { data: row.as_json(only: %i[id topic dismissed_at created_at]) }
  end

  def suggestions
    body = request_body('body', 'manual')
    text = body['body']
    invalid!('body') unless valid_draft_input?(text)
    invalid!('manual') unless [true, false].include?(body.fetch('manual', false))

    result = ::Plugent::KnowledgeDrafts.new(account_id: params[:account_id], actor: current_user).call(text, manual: body.fetch('manual', false))
    render json: { data: result.drafts, meta: { manual_fallback: result.manual_fallback } }
  end

  def create
    attributes = create_attributes(request_body(*FIELDS, 'review_decision'))
    data = with_shop(write: true) do |account|
      record = ::Plugent::KnowledgeEntry.new(attributes.merge('account_id' => account.id))
      save_entry!(record, attributes)
      ::Plugent::ShopContext.mark_data_started!(account)
      serialize_entries([record], account.id).sole
    end
    render json: { data: data }, status: :created
  end

  def update
    body = request_body('revision', *FIELDS)
    attributes = validate_fields!(body.slice(*FIELDS))
    data = with_shop(write: true) do |account|
      record = ::Plugent::KnowledgeEntry.find_by(id: params[:id], account_id: account.id) || missing_resource!
      check_revision!(body['revision'], record)
      record.assign_attributes(attributes.merge(revision: record.revision + 1))
      save_entry!(record, attributes)
      serialize_entries([record], account.id).sole
    end
    render json: { data: data }
  end

  private

  def create_attributes(body)
    attributes = validate_fields!(body.except('review_decision'))
    return attributes unless body.key?('review_decision')

    flags = REVIEW_DECISIONS[body['review_decision']]
    invalid!('review_decision') unless flags && !attributes.keys.intersect?(%w[active private_entry])

    attributes.merge(flags)
  end

  def save_entry!(record, attributes)
    text = [record.title, record.body].compact.join(' ')
    record.private_entry = true if !attributes.key?('private_entry') && ::Plugent::KnowledgeText.private?(text)
    record.timed_offer = true if !attributes.key?('timed_offer') && ::Plugent::KnowledgeText::OFFER.match?(text)
    # Keep private title and body binds out of SQL debug logs during the write.
    record.class.logger.silence(Logger::INFO) { record.save! }
  end

  def validate_fields!(attributes)
    invalid = attributes.reject { |field, value| valid_field?(field, value) }
    invalid!(*invalid.keys) if invalid.any?
    attributes
  end

  def valid_field?(field, value)
    return true if value.nil? && %w[catalogue_item_id category expires_at].include?(field)

    case field
    when 'active', 'private_entry', 'timed_offer' then [true, false].include?(value)
    when 'aliases' then valid_aliases?(value)
    when 'catalogue_item_id' then valid_item_id?(value)
    when 'expires_at' then valid_expiry?(value)
    else value.is_a?(String)
    end
  end

  def valid_aliases?(value)
    value.is_a?(Array) && value.size <= ::Plugent::KnowledgeEntry::MAX_ALIASES &&
      value.all? { |entry| entry.is_a?(String) && entry.length <= ::Plugent::KnowledgeEntry::ALIAS_LENGTH }
  end

  def valid_item_id?(value)
    value.is_a?(Integer) && value.between?(1, (2**63) - 1)
  end

  def valid_draft_input?(text)
    text.is_a?(String) && text.valid_encoding? && text.present? && text.bytesize <= ::Plugent::KnowledgeDrafts::MAX_BYTES
  end

  def valid_expiry?(value)
    value.is_a?(String) && value.bytesize <= 35 && Time.iso8601(value).present?
  rescue ArgumentError
    false
  end

  def serialize_entries(records, account_id)
    eligible_ids = ::Plugent::KnowledgeEntry.eligible_for_assistant(account_id).where(id: records.map(&:id)).ids
    records.map do |record|
      record.slice(:id, :revision, *FIELDS).merge(
        publication_status: record.publication_status, assistant_eligible: eligible_ids.include?(record.id)
      )
    end
  end
end
