# frozen_string_literal: true

class Api::V1::Accounts::Plugent::SettingsController < Api::V1::Accounts::Plugent::BaseController
  ZONE_FEES = %w[delivery_fee_inside_dhaka_bdt delivery_fee_outside_dhaka_bdt].freeze
  FIELDS = (%w[language tone delivery_fee_bdt instructions assistant_channel_overrides delivery_mode fulfillment_method shop_timezone] +
            ZONE_FEES + ::Plugent::BusinessSetting::ASSISTANT_FLAGS).freeze

  def show
    data = with_shop { |account| settings_response(record_for(account)) }
    render json: data
  end

  def update
    body = request_body('revision', *FIELDS)
    attributes = body.slice(*FIELDS)
    validate_attributes!(attributes)

    data = with_shop(write: true) do |account|
      settings = record_for(account)
      check_revision!(body['revision'], settings)
      validate_rate!(attributes)
      settings.update!(attributes.merge(revision: settings.persisted? ? settings.revision + 1 : 1))
      ::Plugent::ShopContext.mark_data_started!(account)
      settings_response(settings)
    end
    render json: data
  end

  private

  def validate_rate!(attributes)
    mode = attributes['delivery_mode']
    invalid!('delivery_mode') if !mode && attributes.key?('fulfillment_method')
    return if mode.nil? || mode == 'unconfigured'

    invalid!('fulfillment_method') unless attributes.key?('fulfillment_method')
    validate_amounts!(mode, attributes)
  end

  def validate_amounts!(mode, attributes)
    return if mode == 'flat' && attributes['delivery_fee_bdt'].present?
    return if mode == 'zoned' && zones_reviewed?(attributes)

    invalid!('delivery_mode')
  end

  def zones_reviewed?(attributes)
    ZONE_FEES.all? { |key| attributes.key?(key) } && attributes.values_at(*ZONE_FEES).compact.any?
  end

  def validate_attributes!(attributes)
    invalid_fields = attributes.reject { |field, value| valid_attribute?(field, value) }
    invalid!(*invalid_fields.keys) if invalid_fields.any?
  end

  def valid_attribute?(field, value)
    return true if value.nil? && (ZONE_FEES.include?(field) || field == 'delivery_fee_bdt')

    case field
    when *ZONE_FEES, 'delivery_fee_bdt' then ::Plugent::Money.valid?(value)
    when *::Plugent::BusinessSetting::ASSISTANT_FLAGS then [true, false].include?(value)
    when 'assistant_channel_overrides' then value.is_a?(Hash) && value.values.none? { |flags| flags.is_a?(Hash) && flags.key?('photo_matching') }
    else value.is_a?(String)
    end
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

  def settings_response(settings)
    reason = ::Plugent::Assistant::PreviewPolicy.new(settings).disabled_reason
    { data: serialize(settings), meta: { preview_mode: 'Agentic', test_chat: { enabled: reason.nil?, reason: reason } } }
  end

  def serialize(settings)
    settings.slice(:language, :tone, :instructions, :assistant_enabled, :model_written_replies).merge(
      assistant_channel_overrides: settings.assistant_channel_overrides.to_h.transform_values { |flags| flags.except('photo_matching') },
      delivery_mode: settings.delivery_mode, fulfillment_method: settings.fulfillment_method, shop_timezone: settings.shop_timezone,
      delivery_fee_bdt: (::Plugent::Money.format(settings.delivery_fee_bdt) if settings.flat_fee_known?),
      delivery_fee_inside_dhaka_bdt: format_optional_fee(settings.delivery_fee_inside_dhaka_bdt),
      delivery_fee_outside_dhaka_bdt: format_optional_fee(settings.delivery_fee_outside_dhaka_bdt),
      revision: settings.persisted? ? settings.revision : 0
    )
  end
end
