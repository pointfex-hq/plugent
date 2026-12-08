# frozen_string_literal: true

class Api::V1::Accounts::Plugent::KnowledgeController < Api::V1::Accounts::Plugent::BaseController
  FIELDS = %w[kind title body active].freeze
  PAGE_SIZE = 50

  def index
    cursor = params[:cursor]
    invalid!('cursor') if cursor && (!cursor.is_a?(String) || !/\A[0-9]{1,18}\z/.match?(cursor))

    rows = with_shop do |account|
      ::Plugent::KnowledgeEntry.where(account_id: account.id, id: (cursor.to_i + 1)..).order(:id).limit(PAGE_SIZE + 1).to_a
    end
    page = rows.first(PAGE_SIZE)
    next_cursor = page.last.id.to_s if rows.size > PAGE_SIZE
    render json: { data: page.map { |record| serialize(record) }, meta: { next_cursor: next_cursor } }
  end

  def create
    attributes = validate_fields!(request_body(*FIELDS))
    data = with_shop(write: true) do |account|
      record = ::Plugent::KnowledgeEntry.create!(attributes.merge('account_id' => account.id))
      ::Plugent::ShopContext.mark_data_started!(account)
      serialize(record)
    end
    render json: { data: data }, status: :created
  end

  def update
    body = request_body('revision', *FIELDS)
    attributes = validate_fields!(body.slice(*FIELDS))
    data = with_shop(write: true) do |account|
      record = ::Plugent::KnowledgeEntry.find_by(id: params[:id], account_id: account.id) || missing_resource!
      check_revision!(body['revision'], record)
      record.update!(attributes.merge(revision: record.revision + 1))
      serialize(record)
    end
    render json: { data: data }
  end

  private

  def validate_fields!(attributes)
    invalid = attributes.reject do |field, value|
      field == 'active' ? [true, false].include?(value) : value.is_a?(String)
    end
    invalid!(*invalid.keys) if invalid.any?
    attributes
  end

  def serialize(record)
    record.slice(:id, :kind, :title, :body, :active, :revision)
  end
end
