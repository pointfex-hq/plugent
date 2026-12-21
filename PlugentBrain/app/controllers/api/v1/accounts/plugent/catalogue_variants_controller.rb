# frozen_string_literal: true

class Api::V1::Accounts::Plugent::CatalogueVariantsController < Api::V1::Accounts::Plugent::BaseController
  after_action :queue_search_index, only: %i[create update destroy]
  MAX_VARIANTS = 50

  rescue_from ActiveRecord::RecordNotUnique, with: :render_duplicate_options

  def create
    attributes = request_body(*::Plugent::CatalogueFields::VARIANT, *::Plugent::CatalogueEdit::CONTROLS)
    ::Plugent::CatalogueFields.validate!(attributes)
    data = with_shop(write: true) do |account|
      item = catalogue_item!(account, params[:catalogue_id])
      scope = variants(account, item)
      raise ::Plugent::RequestError.new(:unprocessable_entity, 'variant_limit') if scope.count >= MAX_VARIANTS

      record = scope.new
      record.reviewed_keys = ::Plugent::CatalogueEdit.new(item, attributes).prepare!(variant: record)
      record.update!(attributes)
      serialize_variant(record)
    end
    render json: { data: data }, status: :created
  end

  def update
    body = request_body('revision', *::Plugent::CatalogueFields::VARIANT, *::Plugent::CatalogueEdit::CONTROLS)
    attributes = body.except('revision')
    ::Plugent::CatalogueFields.validate!(attributes)
    data = with_shop(write: true) do |account|
      record = variant!(account)
      check_revision!(body['revision'], record)
      record.reviewed_keys = ::Plugent::CatalogueEdit.new(record.catalogue_item, attributes).prepare!(variant: record)
      record.update!(attributes.merge(revision: record.revision + 1))
      serialize_variant(record)
    end
    render json: { data: data }
  end

  def destroy
    body = request_body('revision')
    with_shop(write: true) do |account|
      record = variant!(account)
      check_revision!(body['revision'], record)
      record.destroy!
    end
    head :no_content
  end

  private

  def variants(account, item)
    ::Plugent::CatalogueVariant.where(account_id: account.id, catalogue_item_id: item.id)
  end

  def variant!(account)
    item = catalogue_item!(account, params[:catalogue_id])
    variants(account, item).find_by(id: params[:id]) || missing_resource!
  end

  def render_duplicate_options
    render_plugent_error(:conflict, 'duplicate_options', ['options'])
  end
end
