# frozen_string_literal: true

class Api::V1::Accounts::Plugent::SettingsController < Api::V1::Accounts::Plugent::BaseController
  FIELDS = %w[language tone delivery_fee_bdt instructions].freeze

  def show
    data = with_shop { |account| serialize(record_for(account)) }
    render json: { data: data }
  end

  def update
    body = request_body('revision', *FIELDS)
    attributes = body.slice(*FIELDS)
    invalid!(*attributes.keys) unless attributes.values.all?(String)
    invalid!('delivery_fee_bdt') if attributes.key?('delivery_fee_bdt') && !::Plugent::Money.valid?(attributes['delivery_fee_bdt'])

    data = with_shop(write: true) do |account|
      settings = record_for(account)
      check_revision!(body['revision'], settings)
      settings.update!(attributes.merge(revision: settings.persisted? ? settings.revision + 1 : 1))
      ::Plugent::ShopContext.mark_data_started!(account)
      serialize(settings)
    end
    render json: { data: data }
  end

  private

  def record_for(account)
    settings = ::Plugent::BusinessSetting.find_or_initialize_by(account_id: account.id)
    return settings if settings.persisted?

    profile = ::Plugent::SetupProfile.find_by(account_id: account.id)
    settings.tone = ::Plugent::Templates.fetch(profile.template_key).fetch(:tone) if profile
    settings
  end

  def serialize(settings)
    settings.slice(:language, :tone, :instructions).merge(
      delivery_fee_bdt: ::Plugent::Money.format(settings.delivery_fee_bdt),
      revision: settings.persisted? ? settings.revision : 0
    )
  end
end
