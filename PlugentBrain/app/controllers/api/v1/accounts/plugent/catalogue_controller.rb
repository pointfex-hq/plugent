# frozen_string_literal: true

class Api::V1::Accounts::Plugent::CatalogueController < Api::V1::Accounts::Plugent::BaseController
  after_action :queue_search_index, only: %i[create update destroy]
  PAGE_SIZE = 50
  CURSOR = /\A[1-9]\d{0,18}\z/
  TEXT_FIELDS = %w[kind name sku price_mode status description category].freeze

  rescue_from ActiveRecord::RecordNotUnique, with: :render_duplicate_sku

  def index
    cursor = params[:cursor]
    return render_plugent_error(:unprocessable_entity, 'invalid_cursor', ['cursor']) unless valid_cursor?(cursor)

    payload = with_shop { |account| catalogue_page(account, cursor) }
    render json: payload
  end

  def show
    data = with_shop do |account|
      item = catalogue_item!(account, params[:id])
      images = images_for(item)
      warnings = item.kind == 'product' && images.empty? ? ['image_missing'] : []
      result = serialize_item(item).merge(variants: variants_for(item), images: images, readiness: warnings)
      if params[:workspace] == 'true'
        result[:published] = ::Plugent::PublishedShopData.new(account.id).published_item(item.id)
        result[:detail_limit] = ::Plugent::CatalogueFields::MAX_DETAILS
      end
      result
    end
    render json: { data: data }
  end

  def create
    attributes = item_attributes
    item = with_shop(write: true) do |account|
      attributes['status'] ||= 'hidden'
      created = ::Plugent::CatalogueItem.new(account: account, category: attributes['category'])
      created.reviewed_keys = ::Plugent::CatalogueEdit.new(created, attributes).prepare!
      created.update!(attributes)
      ::Plugent::ShopContext.mark_data_started!(account)
      serialize_item(created)
    end
    render json: { data: item }, status: :created
  end

  def update
    body = request_body('revision', *::Plugent::CatalogueFields::ITEM, *::Plugent::CatalogueEdit::CONTROLS)
    attributes = checked_attributes(body.except('revision'))
    data = with_shop(write: true) do |account|
      item = catalogue_item!(account, params[:id])
      check_revision!(body['revision'], item)
      item.category = attributes['category'] if attributes.key?('category')
      item.reviewed_keys = ::Plugent::CatalogueEdit.new(item, attributes).prepare!
      item.update!(attributes.merge(revision: item.revision + 1))
      serialize_item(item)
    end
    render json: { data: data }
  end

  def destroy
    body = request_body('revision')
    with_shop(write: true) do |account|
      item = catalogue_item!(account, params[:id])
      check_revision!(body['revision'], item)
      ::Plugent::CatalogueImage.where(account_id: account.id, catalogue_item_id: item.id).destroy_all
      item.update!(status: 'archived', revision: item.revision + 1)
    end
    head :no_content
  end

  private

  def catalogue_page(account, cursor)
    scope = ::Plugent::CatalogueItem.where(account_id: account.id).where.not(status: 'archived')
    scope = scope.where(id: (cursor.to_i + 1)..) if cursor
    items = scope.order(:id).limit(PAGE_SIZE + 1).to_a
    page = items.first(PAGE_SIZE)
    next_cursor = page.last.id.to_s if items.size > PAGE_SIZE
    meta = { next_cursor: next_cursor }
    if params[:workspace] == 'true'
      if cursor.nil?
        fields = ::Plugent::ShopField.where(account_id: account.id).where.not(publication: 'retired').order(:id)
        meta[:labels] = fields.select { |field| field.publication == 'published' && field.definition['uses'].include?('display') }
                              .to_h { |field| [field.storage_key, field.definition['label']] }
        meta[:private_count] = fields.count { |field| field.publication == 'private' }
        version = ::Plugent::PublicationVersion.find_by(account_id: account.id)
        meta[:pending] = version.present? && version.version > version.published_version
      end
      # List projections exclude private values and long descriptions, even for the Owner.
      data = page.map do |item|
        item.slice(:id, :revision, :name, :sku, :kind, :category, :stock, :status, :price_mode)
            .merge(price_bdt: item.price_bdt && ::Plugent::Money.format(item.price_bdt),
                   custom_fields: item.custom_fields.except('assistant_aliases'))
      end
      return { data: data, meta: meta }
    end
    { data: page.map { |item| serialize_item(item) }, meta: meta }
  end

  def valid_cursor?(cursor)
    cursor.nil? || (cursor.is_a?(String) && CURSOR.match?(cursor) && cursor.to_i < ((2**63) - 1))
  end

  def item_attributes
    checked_attributes(request_body(*::Plugent::CatalogueFields::ITEM, *::Plugent::CatalogueEdit::CONTROLS))
  end

  def checked_attributes(attributes)
    ::Plugent::CatalogueFields.validate!(attributes, text_fields: TEXT_FIELDS)
    invalid!('status') if attributes.key?('status') && %w[visible hidden].exclude?(attributes['status'])
    invalid!('description') if attributes.key?('description') && attributes['description'].nil?
    attributes
  end

  def serialize_item(item)
    owner = current_user.account_users.exists?(account_id: item.account_id, role: :administrator)
    item.slice(:id, :kind, :name, :sku, :price_mode, :stock, :status, :revision, :description, :category).merge(
      'custom_fields' => owner ? item.owner_fields : item.custom_fields,
      'price_bdt' => item.price_bdt && ::Plugent::Money.format(item.price_bdt)
    )
  end

  def variants_for(item)
    ::Plugent::CatalogueVariant.where(account_id: item.account_id, catalogue_item_id: item.id).order(:id).map { |variant| serialize_variant(variant) }
  end

  def images_for(item)
    ::Plugent::CatalogueImage.where(account_id: item.account_id, catalogue_item_id: item.id).order(:created_at).pluck(:id).map { |id| { id: id } }
  end

  def render_duplicate_sku
    render_plugent_error(:conflict, 'duplicate_sku', ['sku'])
  end
end
