# frozen_string_literal: true

class Api::V1::Accounts::Plugent::AnswerPreviewController < Api::V1::Accounts::Plugent::BaseController
  CURSOR = /\A(?:0|[1-9]\d{0,18})\z/

  def show
    item_cursor = cursor!(:item_cursor)
    knowledge_cursor = cursor!(:knowledge_cursor)
    data = with_shop do |account|
      ::Plugent::PublishedShopData.new(account.id).preview(item_cursor: item_cursor, knowledge_cursor: knowledge_cursor)
    end
    render json: { data: data }
  end

  private

  def cursor!(key)
    value = params[key]
    return 0 if value.nil?

    invalid!(key.to_s) unless value.is_a?(String) && CURSOR.match?(value) && value.to_i < (2**63) - 1
    value.to_i
  end
end
