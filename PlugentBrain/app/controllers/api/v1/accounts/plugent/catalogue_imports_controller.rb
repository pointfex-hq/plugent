# frozen_string_literal: true

class Api::V1::Accounts::Plugent::CatalogueImportsController < Api::V1::Accounts::Plugent::BaseController
  after_action :queue_search_index, only: :confirm
  PREVIEW_ID = /\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/i

  def template
    key, definition = with_shop { |account| importer(account).template }
    filename = "plugent-#{key}-v#{definition.fetch(:version)}.csv"
    send_data ::Plugent::CatalogueCsv.download(definition), filename: filename, type: 'text/csv; charset=utf-8'
  end

  def inspect_headers
    upload = csv_upload(request_body('file')['file'])
    data = with_shop { |account| importer(account).inspect_headers(upload.read) }
    render json: { data: data }
  end

  def preview
    body = request_body('file', 'mapping', 'update_existing')
    updates = body.fetch('update_existing', 'false')
    invalid!('update_existing') unless %w[true false].include?(updates)
    upload = csv_upload(body['file'])
    mapping = parse_mapping(body['mapping']) if body.key?('mapping')
    data = with_shop(write: true) { |account| importer(account).preview(upload.read, mapping: mapping, update_existing: updates == 'true') }
    render json: { data: data }, status: :created
  end

  def show
    id = checked_id(params[:id])
    data = with_shop { |account| importer(account).pending(id) }
    render json: { data: data }
  end

  def confirm
    body = request_body('preview_id', 'confirmed', 'visible_rows', 'update_rows', 'create_rows')
    id = checked_id(body['preview_id'])
    invalid!('confirmed') unless body['confirmed'] == true

    updates = body.fetch('update_rows', [])
    invalid!('update_rows') unless updates.is_a?(Array) && updates.all?(Integer) && updates.uniq == updates
    creates = body['create_rows']
    invalid!('create_rows') if body.key?('create_rows') && !(creates.is_a?(Array) && creates.all?(Integer) && creates.uniq == creates)
    rows = body.fetch('visible_rows', [])
    invalid!('visible_rows') unless rows.is_a?(Array) && rows.all?(Integer) && rows.uniq == rows
    data = with_shop(write: true) { |account| importer(account).confirm(id, visible_rows: rows, update_rows: updates, create_rows: creates) }
    render json: { data: data }
  end

  private

  def csv_upload(upload)
    invalid!('file') unless upload.is_a?(ActionDispatch::Http::UploadedFile)
    raise ::Plugent::RequestError.new(:content_too_large, 'csv_limit') if upload.size > ::Plugent::CatalogueCsv::MAX_BYTES

    upload
  end

  def parse_mapping(value)
    invalid_mapping! unless value.is_a?(String) && value.bytesize <= ::Plugent::CatalogueCsv::MAX_BYTES

    mapping = JSON.parse(value, max_nesting: 2, allow_duplicate_key: false)
    invalid_mapping! unless mapping.is_a?(Hash)

    mapping
  rescue JSON::ParserError
    invalid_mapping!
  end

  def invalid_mapping!
    raise ::Plugent::RequestError.new(:unprocessable_entity, 'invalid_csv_mapping')
  end

  def checked_id(id)
    invalid!('preview_id') unless id.is_a?(String) && PREVIEW_ID.match?(id)
    id
  end

  def importer(account)
    ::Plugent::CatalogueImport.new(account, current_user)
  end
end
