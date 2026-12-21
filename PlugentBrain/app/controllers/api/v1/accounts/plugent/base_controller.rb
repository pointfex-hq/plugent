# frozen_string_literal: true

class Api::V1::Accounts::Plugent::BaseController < Api::BaseController
  wrap_parameters false
  skip_before_action :authenticate_user!, :authenticate_access_token!, :validate_bot_access_token!
  before_action :require_dashboard_user

  rescue_from ::Plugent::RequestError, with: :render_request_error
  rescue_from ::Plugent::ShopContext::MissingMembership, with: :render_missing_account
  rescue_from ::Plugent::ShopContext::WriteDenied, with: :render_write_denied
  rescue_from ::Plugent::ShopContext::DeletionPending, with: :render_deletion_pending
  rescue_from ActiveRecord::RecordInvalid, with: :render_invalid_record

  private

  def with_shop(write: false, owner: true, &)
    ::Plugent::ShopContext.with(account_id: params[:account_id], actor: current_user, write: write, owner: owner, &)
  end

  # Meaning search re-reads the published rows after an Owner change. A no-op when the text encoder is off.
  def queue_search_index
    ::Plugent::IndexSearchEmbeddingsJob.enqueue(params[:account_id].to_i) if response.successful?
  end

  def require_dashboard_user
    return if !authenticate_by_access_token? && current_user.is_a?(User)

    render_plugent_error(:unauthorized, 'authentication_required')
  end

  def request_body(*allowed)
    body = request.request_parameters
    invalid!('request') if (body.keys - allowed).any?
    body
  end

  def invalid!(*fields)
    raise ::Plugent::RequestError.new(:unprocessable_entity, 'invalid_fields', fields)
  end

  def check_revision!(expected, record)
    invalid!('revision') unless expected.is_a?(Integer) && expected >= 0
    return if expected == (record.persisted? ? record.revision : 0)

    raise ::Plugent::RequestError.new(:conflict, 'stale_revision', ['revision'])
  end

  def catalogue_item!(account, id)
    ::Plugent::CatalogueItem.where(account_id: account.id).where.not(status: 'archived').find_by(id: id) || missing_resource!
  end

  def serialize_variant(variant)
    owner = current_user.account_users.exists?(account_id: variant.account_id, role: :administrator)
    options = owner ? variant.owner_options : variant.options
    variant.slice(:id, :stock, :revision).merge('options' => options, 'price_bdt' => variant.price_bdt && ::Plugent::Money.format(variant.price_bdt))
  end

  def missing_resource!
    raise ::Plugent::RequestError.new(:not_found, 'record_not_found')
  end

  def render_plugent_error(status, code, fields = [])
    render json: { error: { code: code, message: I18n.t("plugent.catalogue.errors.#{code}"), fields: fields } }, status: status
  end

  def render_request_error(error)
    render_plugent_error(error.status, error.code, error.fields)
  end

  def render_missing_account
    render_plugent_error(:not_found, 'account_not_found')
  end

  def render_write_denied
    render_plugent_error(:forbidden, 'owner_required')
  end

  def render_deletion_pending
    render_plugent_error(:conflict, 'account_pending_deletion')
  end

  def render_invalid_record(error)
    render_plugent_error(:unprocessable_entity, 'invalid_fields', error.record.errors.attribute_names)
  end
end
