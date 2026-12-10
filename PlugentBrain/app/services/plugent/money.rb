# frozen_string_literal: true

module Plugent::Money
  AMOUNT = /\A\d{1,10}(?:\.\d{1,2})?\z/

  def self.valid?(value)
    value.is_a?(String) && AMOUNT.match?(value)
  end

  def self.format(amount)
    whole, fractional = amount.to_s('F').split('.')
    "#{whole}.#{fractional.ljust(2, '0')}"
  end
end
