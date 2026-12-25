# frozen_string_literal: true

# Daily completed preview counters, independent of billing and shop records.
module Plugent::Assistant::PreviewOperations
  FIELDS = %i[turns attempts provider_errors rejected blocked fallbacks gaps verified missing settled prompt_bytes].freeze
  module_function

  def record(payload, redis: nil)
    trace = payload[:trace]
    return unless trace && payload[:outcome] != 'suppressed'

    events = Array(trace[:events]).pluck(:type)
    attempts = trace[:attempts].to_i
    settled = trace[:settled_micro_bdt]
    verified = payload[:outcome] == 'answer' && !Plugent::Assistant::TurnResult.preview_only?(payload)
    units = verified ? Array(payload[:sources]).sum { |source| Array(source[:fields_used]).uniq.size } : 0
    stats = {
      turns: 1, attempts: attempts, provider_errors: events.count('provider_error'),
      rejected: events.count('output_rejected'), blocked: events.count('budget_rejected'),
      fallbacks: payload[:outcome] == 'safe_fallback' ? 1 : 0,
      gaps: trace[:unresolved_count].to_i, verified: payload[:quote_preview] ? 1 : units,
      missing: attempts.positive? && settled.nil? ? 1 : 0, settled: settled.to_i,
      prompt_bytes: trace[:prompt_bytes].to_i
    }
    bucket = key
    (redis || connection).multi do |tx|
      stats.each { |name, count| tx.hincrby(bucket, name.to_s, count) }
      tx.expire(bucket, 3.days.to_i)
    end
  rescue Redis::BaseError
    nil
  end

  def today(redis: nil)
    counts = (redis || connection).hmget(key, *FIELDS.map(&:to_s))
    data = FIELDS.zip(counts.map(&:to_i)).to_h
    if data[:missing].zero? && data[:verified].positive?
      data[:per_unit] = format('%.6f', data[:settled].fdiv(data[:verified] * 1_000_000))
    end
    data
  rescue Redis::BaseError
    nil
  end

  def key
    "plugent:#{Rails.env}:preview-ops:#{Time.current.in_time_zone(Plugent::Assistant::SpendLedger::TIMEZONE).to_date.iso8601}"
  end

  def connection
    Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
  end
end
