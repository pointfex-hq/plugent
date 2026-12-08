# frozen_string_literal: true

class Api::V1::Accounts::Plugent::CatalogueController < Api::BaseController
  PAGE_SIZE = 50
  CURSOR = /\A[1-9]\d{0,18}\z/
  AMOUNT = /\A\d{1,10}(?:\.\d{1,2})?\z/
  ITEM_FIELDS = %w[kind name sku price_mode price_bdt stock].freeze

  wrap_parameters false
  skip_before_action :authenticate_user!, :authenticate_access_token!, :validate_bot_access_token!
  before_action :require_dashboard_user

  rescue_from ::Plugent::ShopContext::MissingMembership, with: :render_missing_account
  rescue_from ::Plugent::ShopContext::WriteDenied, with: :render_write_denied
  rescue_from ::Plugent::ShopContext::DeletionPending, with: :render_deletion_pending
  rescue_from ActiveRecord::RecordInvalid, with: :render_invalid_item
  rescue_from ActiveRecord::RecordNotUnique, with: :render_duplicate_sku

  def index
    cursor = params[:cursor]
    return catalogue_error(:unprocessable_entity, 'invalid_cursor', ['cursor']) unless valid_cursor?(cursor)

    payload = ::Plugent::ShopContext.with(account_id: params[:account_id], actor: current_user) do |account|
      catalogue_page(account, cursor)
    end
    render json: payload
  end

  def create
    attributes = request.request_parameters
    invalid_fields = invalid_item_fields(attributes)
    return catalogue_error(:unprocessable_entity, 'invalid_fields', invalid_fields) if invalid_fields.any?

    item = ::Plugent::ShopContext.with(account_id: params[:account_id], actor: current_user, write: true) do |account|
      created = ::Plugent::CatalogueItem.create!(attributes.merge('account' => account))
      account.update!(plugent_catalogue_started: true) unless account.plugent_catalogue_started?
      serialize_item(created)
    end

    render json: { data: item }, status: :created
  end

  private

  def require_dashboard_user
    return if !authenticate_by_access_token? && current_user.is_a?(User)

    catalogue_error(:unauthorized, 'authentication_required')
  end

  def catalogue_page(account, cursor)
    scope = ::Plugent::CatalogueItem.where(account_id: account.id).where.not(status: 'archived')
    scope = scope.where(id: (cursor.to_i + 1)..) if cursor
    items = scope.order(:id).limit(PAGE_SIZE + 1).to_a
    page = items.first(PAGE_SIZE)
    next_cursor = page.last.id.to_s if items.size > PAGE_SIZE

    { data: page.map { |item| serialize_item(item) }, meta: { next_cursor: next_cursor } }
  end

  def valid_cursor?(cursor)
    cursor.nil? || (cursor.is_a?(String) && CURSOR.match?(cursor) && cursor.to_i < ((2**63) - 1))
  end

  def invalid_item_fields(attributes)
    return ['request'] if (attributes.keys - ITEM_FIELDS).any?

    errors = %w[kind name price_mode].reject { |field| attributes[field].is_a?(String) }
    errors << 'sku' unless attributes['sku'].nil? || attributes['sku'].is_a?(String)
    errors << 'price_bdt' unless valid_amount?(attributes['price_bdt'])
    errors << 'stock' unless valid_stock?(attributes['stock'])
    errors
  end

  def valid_amount?(amount)
    amount.nil? || (amount.is_a?(String) && AMOUNT.match?(amount))
  end

  def valid_stock?(stock)
    stock.nil? || (stock.is_a?(Integer) && stock.between?(0, 2_147_483_647))
  end

  def serialize_item(item)
    data = item.as_json(only: %i[id kind name sku price_mode stock status revision])
    data.merge('price_bdt' => decimal_price(item.price_bdt))
  end

  def decimal_price(price)
    return if price.nil?

    whole, fractional = price.to_s('F').split('.')
    "#{whole}.#{fractional.ljust(2, '0')}"
  end

  def catalogue_error(status, code, fields = [])
    render json: { error: { code: code, message: I18n.t("plugent.catalogue.errors.#{code}"), fields: fields } }, status: status
  end

  def render_missing_account
    catalogue_error(:not_found, 'account_not_found')
  end

  def render_write_denied
    catalogue_error(:forbidden, 'owner_required')
  end

  def render_deletion_pending
    catalogue_error(:conflict, 'account_pending_deletion')
  end

  def render_invalid_item(exception)
    catalogue_error(:unprocessable_entity, 'invalid_fields', exception.record.errors.attribute_names)
  end

  def render_duplicate_sku
    catalogue_error(:conflict, 'duplicate_sku', ['sku'])
  end
end
