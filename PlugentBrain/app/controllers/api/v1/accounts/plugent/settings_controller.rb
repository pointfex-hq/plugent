# frozen_string_literal: true

class Api::V1::Accounts::Plugent::SettingsController < Api::V1::Accounts::Plugent::BaseController
  ZONE_FEES = %w[delivery_fee_inside_dhaka_bdt delivery_fee_outside_dhaka_bdt].freeze
  FIELDS = %w[language tone delivery_fee_bdt instructions].concat(ZONE_FEES).freeze

  def show
    data = with_shop { |account| serialize(record_for(account)) }
    render json: { data: data }
  end

  def update
    body = request_body('revision', *FIELDS)
    attributes = body.slice(*FIELDS)
    validate_attributes!(attributes)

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

  def validate_attributes!(attributes)
    invalid_fields = attributes.reject do |field, value|
      case field
      when *ZONE_FEES then value.nil? || ::Plugent::Money.valid?(value)
      when 'delivery_fee_bdt' then ::Plugent::Money.valid?(value)
      else value.is_a?(String)
      end
    end
    invalid!(*invalid_fields.keys) if invalid_fields.any?
  end

  def record_for(account)
    settings = ::Plugent::BusinessSetting.find_or_initialize_by(account_id: account.id)
    return settings if settings.persisted?

    profile = ::Plugent::SetupProfile.find_by(account_id: account.id)
    settings.tone = ::Plugent::Templates.fetch(profile.template_key).fetch(:tone) if profile
    settings
  end

  def format_optional_fee(value)
    ::Plugent::Money.format(value) unless value.nil?
  end

  def serialize(settings)
    settings.slice(:language, :tone, :instructions).merge(
      delivery_fee_bdt: ::Plugent::Money.format(settings.delivery_fee_bdt),
      delivery_fee_inside_dhaka_bdt: format_optional_fee(settings.delivery_fee_inside_dhaka_bdt),
      delivery_fee_outside_dhaka_bdt: format_optional_fee(settings.delivery_fee_outside_dhaka_bdt),
      revision: settings.persisted? ? settings.revision : 0
    )
  end
end
