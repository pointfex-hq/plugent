# frozen_string_literal: true

class Plugent::BusinessSetting < ApplicationRecord
  self.table_name = 'plugent.business_settings'

  ASSISTANT_FLAGS = %w[assistant_enabled model_written_replies].freeze
  ASSISTANT_OVERRIDE_FLAGS = (ASSISTANT_FLAGS + %w[photo_matching]).freeze
  ASSISTANT_CHANNELS = %w[test_chat web facebook instagram].freeze

  belongs_to :account
  validate :valid_assistant_overrides
  validates :delivery_mode, inclusion: { in: %w[unconfigured flat zoned] }
  validates :fulfillment_method, inclusion: { in: %w[delivery pickup] }
  validates :shop_timezone, inclusion: { in: TZInfo::Timezone.all_identifiers }
  before_validation :infer_legacy_mode
  after_save { @explicit_mode = false }

  def delivery_mode=(mode)
    @explicit_mode = true
    super
  end

  def delivery_fee_bdt=(amount)
    self.flat_fee_confirmed = !amount.nil?
    super(amount || 0)
  end

  def flat_fee_known?
    flat_fee_confirmed? || delivery_fee_bdt&.positive?
  end

  def delivery_configured?
    return false unless fulfillment_method == 'delivery'

    delivery_mode == 'flat' ? flat_fee_known? : delivery_mode == 'zoned' && zone_fees.any?
  end

  def rate_for(zone, method)
    return unless fulfillment_method == method
    return delivery_fee_bdt if delivery_mode == 'flat' && flat_fee_known?
    return unless delivery_mode == 'zoned'

    { 'inside_dhaka' => delivery_fee_inside_dhaka_bdt, 'outside_dhaka' => delivery_fee_outside_dhaka_bdt }[zone]
  end

  def assistant_flag(flag, channel)
    return false if flag == 'assistant_enabled' && !assistant_enabled?

    assistant_channel_overrides.fetch(channel, {}).fetch(flag) { public_send(flag) }
  end
  validates :language, inclusion: { in: %w[en bn] }
  validates :tone, inclusion: { in: %w[friendly professional] }
  validates :delivery_fee_bdt, numericality: { greater_than_or_equal_to: 0 }
  validates :delivery_fee_inside_dhaka_bdt, :delivery_fee_outside_dhaka_bdt, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :instructions, length: { maximum: 4_000 }

  private

  def zone_fees
    [delivery_fee_inside_dhaka_bdt, delivery_fee_outside_dhaka_bdt].compact
  end

  def infer_legacy_mode
    return if @explicit_mode
    return unless changes.keys.any? { |key| key.start_with?('delivery_fee_', 'flat_fee_confirmed') }

    self[:delivery_mode] = if zone_fees.size == 2
                             'zoned'
                           elsif zone_fees.empty? && flat_fee_known?
                             'flat'
                           else
                             'unconfigured'
                           end
  end

  def valid_assistant_overrides
    overrides = assistant_channel_overrides
    return if overrides.is_a?(Hash) && overrides.all? { |channel, flags| valid_channel_preferences?(channel, flags) }

    errors.add(:assistant_channel_overrides, :invalid)
  end

  def valid_channel_preferences?(channel, flags)
    ASSISTANT_CHANNELS.include?(channel) && flags.is_a?(Hash) &&
      flags.all? { |flag, value| ASSISTANT_OVERRIDE_FLAGS.include?(flag) && [true, false].include?(value) }
  end
end
