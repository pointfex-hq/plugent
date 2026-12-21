# frozen_string_literal: true

class Api::V1::Accounts::Plugent::ShopFieldsController < Api::V1::Accounts::Plugent::BaseController
  after_action :queue_search_index, only: %i[create update]
  def index
    data = with_shop do |account|
      ::Plugent::ShopField.where(account_id: account.id).order(:id).map { |field| serialize(field) }
    end
    render json: { data: data }
  end

  def create
    body = request_body('definition')
    data = with_shop(write: true) do |account|
      definition = validated_definition(account, body['definition'])
      serialize(::Plugent::ShopFieldRegistry.define!(account, **definition))
    end
    render json: { data: data }, status: :created
  end

  def update
    body = request_body('definition', 'publication', 'revision')
    data = with_shop(write: true) do |account|
      field = ::Plugent::ShopField.find_by(account_id: account.id, id: params[:id]) || missing_resource!
      check_revision!(body['revision'], field)
      invalid!('definition') unless body.keys.excluding('revision').one?

      apply_change(account, field, body)
      serialize(field)
    end
    render json: { data: data }
  end

  private

  def apply_change(account, field, body)
    if body.key?('definition')
      definition = validated_definition(account, body['definition'])
      field.update!(definition: ::Plugent::ShopFieldRegistry::DEFAULTS.merge(definition), publication: 'draft')
    else
      invalid!('publication') unless %w[published private retired draft].include?(body['publication'])
      validated_definition(account, field.definition) if body['publication'] == 'published'
      field.update!(publication: body['publication'])
    end
  end

  def validated_definition(account, definition)
    invalid!('definition') unless definition.is_a?(Hash)
    data = ::Plugent::ShopFieldRegistry::DEFAULTS.merge(definition)
    invalid!('definition') unless ::Plugent::ShopFieldDefinition.valid?(data)
    return definition unless data['item_id']

    item = catalogue_item!(account, data['item_id'])
    return definition unless data['variant_id']

    missing_resource! unless ::Plugent::CatalogueVariant.exists?(account_id: account.id, catalogue_item_id: item.id, id: data['variant_id'])

    definition
  end

  def serialize(field)
    field.slice(:id, :storage_key, :definition, :publication, :revision)
  end
end
