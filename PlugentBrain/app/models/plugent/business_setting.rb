# frozen_string_literal: true

class Plugent::BusinessSetting < ApplicationRecord
  self.table_name = 'plugent.business_settings'

  ASSISTANT_FLAGS = %w[assistant_enabled model_written_replies].freeze
  ASSISTANT_OVERRIDE_FLAGS = (ASSISTANT_FLAGS + %w[photo_matching]).freeze
  ASSISTANT_CHANNELS = %w[test_chat web facebook instagram].freeze

  belongs_to :account
  validate :valid_assistant_overrides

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
