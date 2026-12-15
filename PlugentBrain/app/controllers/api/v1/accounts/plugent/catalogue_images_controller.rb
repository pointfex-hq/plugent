# frozen_string_literal: true

class Api::V1::Accounts::Plugent::CatalogueImagesController < Api::V1::Accounts::Plugent::BaseController
  MAX_IMAGES = 4

  before_action :prevent_media_caching

  def show
    bytes = with_shop(owner: false) { |account| image!(account).bytes }
    send_data bytes, type: 'image/webp', disposition: 'inline', filename: 'product.webp'
  end

  def create
    upload = request_body('file')['file']
    with_shop { |account| catalogue_item!(account, params[:catalogue_id]) }
    bytes = ::Plugent::CatalogueImageBytes.from_upload(upload)
    id = with_shop(write: true) do |account|
      item = catalogue_item!(account, params[:catalogue_id])
      scope = images(account, item)
      raise ::Plugent::RequestError.new(:unprocessable_entity, 'image_count_limit') if scope.count >= MAX_IMAGES

      scope.create!(bytes: bytes, byte_count: bytes.bytesize).id
    end
    enqueue_indexing(id)
    render json: { data: { id: id } }, status: :created
  end

  def destroy
    with_shop(write: true) { |account| image!(account).destroy! }
    head :no_content
  end

  private

  def enqueue_indexing(id)
    return if ::Plugent::Assistant::PreviewPolicy.photo_matching_disabled?
    return unless ::Plugent::Assistant::PhotoEncoder.configured?

    ::Plugent::IndexCataloguePhotoJob.perform_later(params[:account_id].to_i, current_user.id, id)
  end

  def images(account, item)
    ::Plugent::CatalogueImage.where(account_id: account.id, catalogue_item_id: item.id)
  end

  def image!(account)
    item = catalogue_item!(account, params[:catalogue_id])
    images(account, item).find_by(id: params[:id]) || missing_resource!
  end

  def prevent_media_caching
    response.headers['Cache-Control'] = 'private, no-store, max-age=0'
  end
end
