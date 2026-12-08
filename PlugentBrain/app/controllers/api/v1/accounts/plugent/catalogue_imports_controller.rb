# frozen_string_literal: true

class Api::V1::Accounts::Plugent::CatalogueImportsController < Api::V1::Accounts::Plugent::BaseController
  PREVIEW_ID = /\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z/i

  def template
    key, definition = with_shop { |account| importer(account).template }
    filename = "plugent-#{key}-v#{definition.fetch(:version)}.csv"
    send_data ::Plugent::CatalogueCsv.download(definition), filename: filename, type: 'text/csv; charset=utf-8'
  end

  def preview
    upload = request_body('file')['file']
    invalid!('file') unless upload.is_a?(ActionDispatch::Http::UploadedFile)
    max = ::Plugent::CatalogueCsv::MAX_BYTES
    raise ::Plugent::RequestError.new(:content_too_large, 'csv_limit') if upload.size > max

    data = with_shop(write: true) { |account| importer(account).preview(upload.read(max)) }
    render json: { data: data }, status: :created
  end

  def show
    id = checked_id(params[:id])
    data = with_shop { |account| importer(account).pending(id) }
    render json: { data: data }
  end

  def confirm
    body = request_body('preview_id', 'confirmed')
    id = checked_id(body['preview_id'])
    invalid!('confirmed') unless body['confirmed'] == true

    data = with_shop(write: true) { |account| importer(account).confirm(id) }
    render json: { data: data }
  end

  private

  def checked_id(id)
    invalid!('preview_id') unless id.is_a?(String) && PREVIEW_ID.match?(id)
    id
  end

  def importer(account)
    ::Plugent::CatalogueImport.new(account, current_user)
  end
end
