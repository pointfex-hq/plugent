# frozen_string_literal: true

module Plugent::Assistant::ProviderPricing
  PROMPT_FRAMING_TOKENS = 512

  module_function

  def usd_to_bdt_rate
    value = BigDecimal(ENV.fetch('PLUGENT_USD_TO_BDT_RATE', '125'), exception: false)
    return value if value&.finite? && value.positive?

    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured'
  end

  def reservation_microusd(adapter, http_request, request)
    input_rate, output_rate = resolve_rates(adapter)
    # Reserve one token per wire byte plus template framing. This includes tool
    # schemas, arguments and results and avoids a tokenizer-specific bytes/token ratio.
    input_tokens = http_request.body.bytesize + PROMPT_FRAMING_TOKENS
    (input_rate * input_tokens) + (output_rate * (request.max_output_tokens || adapter.max_output_tokens))
  end

  def resolve_rates(adapter)
    adapter.profile_rates ||
      configured_rates("PLUGENT_#{adapter.provider_name.upcase}", adapter.model) ||
      (adapter.allow_generic_rates? && configured_rates('PLUGENT_LLM', adapter.model)) ||
      adapter.rates ||
      raise(Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured')
  end

  def configured_rates(prefix, model)
    raw = ENV.values_at("#{prefix}_INPUT_RATE_USD_PER_M", "#{prefix}_OUTPUT_RATE_USD_PER_M").map(&:presence)
    return if raw.none?
    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured' unless ENV["#{prefix}_RATES_MODEL"] == model

    raw.map { |rate| parse_rate(rate) }
  end

  def parse_rate(raw)
    rate = BigDecimal(raw.to_s, exception: false)
    return rate if rate&.finite? && rate >= 0

    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured'
  end
end
