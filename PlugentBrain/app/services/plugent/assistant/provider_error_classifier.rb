# frozen_string_literal: true

module Plugent::Assistant::ProviderErrorClassifier
  MAX_ERROR_BODY_BYTES = 4_096
  STAGES = %w[request_build budget_reserve http_exchange response_parse].freeze
  FAILURE_CLASSES = %w[
    bad_request auth_error rate_limit server_error timeout malformed_output configuration unknown
  ].freeze
  ERROR_CODES = %w[
    invalid_request_error tool_use_failed json_validate_failed context_length_exceeded
    rate_limit_exceeded insufficient_quota model_not_found model_decommissioned
    authentication_error invalid_api_key permission_denied invalid_argument
    failed_precondition resource_exhausted deadline_exceeded service_unavailable
    internal_error server_error bad_gateway gateway_timeout unknown
  ].freeze
  KNOWN_ERROR_CODES = (ERROR_CODES - ['unknown']).freeze

  RATE_HEADERS = %w[
    retry-after x-ratelimit-limit-requests x-ratelimit-limit-tokens
    x-ratelimit-remaining-requests x-ratelimit-remaining-tokens
  ].freeze

  module_function

  def record_request_size(http_request, trace, framing: nil)
    bytes = http_request.body.to_s.bytesize
    trace[:wire_bytes] = bytes
    trace[:estimated_input_tokens] = bytes + framing if framing
  end

  def read_rate_headers(response, trace)
    RATE_HEADERS.each do |header|
      value = response[header]
      next unless value&.match?(/\A\d{1,10}\z/)

      key = header == 'retry-after' ? :retry_after_seconds : header.tr('-', '_').to_sym
      trace[key] = value.to_i
      trace[:retry_after] = value.to_i if header == 'retry-after'
    end
  end

  def record_http_error(response, trace)
    reason = http_error_reason(trace[:http_status])
    trace[:provider_error_code] = extract_code(response.body)
    trace[:failure_class] = classify(reason: reason, http_status: trace[:http_status])
    reason
  end

  def http_error_reason(http_status)
    return 'provider_quota' if http_status == 429
    return 'provider_auth_failed' if [401, 403].include?(http_status)

    'provider_unavailable'
  end

  def extract_code(raw_body)
    return 'unknown' unless raw_body.is_a?(String) && raw_body.present?

    bounded = raw_body.byteslice(0, MAX_ERROR_BODY_BYTES).to_s.scrub('')
    parsed = JSON.parse(bounded)
    return 'unknown' unless parsed.is_a?(Hash)

    candidates = candidate_codes(parsed)
    candidates.find { |code| KNOWN_ERROR_CODES.include?(code) } || 'unknown'
  rescue JSON::ParserError
    'unknown'
  end

  def classify(reason:, http_status:)
    return 'bad_request' if http_status == 400
    return 'auth_error' if [401, 403].include?(http_status)
    return 'rate_limit' if http_status == 429 || reason == 'provider_quota'
    return 'server_error' if http_status.is_a?(Integer) && http_status >= 500

    classify_non_http_reason(reason)
  end

  def allowlisted_stage(value)
    STAGES.include?(value) ? value : nil
  end

  def allowlisted_failure_class(value)
    FAILURE_CLASSES.include?(value) ? value : nil
  end

  def allowlisted_error_code(value)
    ERROR_CODES.include?(value) ? value : nil
  end

  def candidate_codes(parsed)
    error = parsed['error'].is_a?(Hash) ? parsed['error'] : {}
    [error['code'], error['type'], error['status'], parsed['code'], parsed['type']]
      .select { |value| value.is_a?(String) && value.bytesize.between?(1, 64) }
      .map { |value| value.strip.downcase }
  end

  def classify_non_http_reason(reason)
    case reason
    when 'provider_timeout' then 'timeout'
    when 'invalid_output' then 'malformed_output'
    when 'provider_unconfigured', 'provider_capability_unsupported' then 'configuration'
    else 'unknown'
    end
  end
end
