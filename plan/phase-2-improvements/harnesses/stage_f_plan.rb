# frozen_string_literal: true

# Offline only. No application boot, credentials, network client, or independent fixtures.
require 'json'
require 'digest'

module StageFPlan
  MAX_ATTEMPTS = 100
  MAX_MICRO_BDT = 100_000_000
  CASES = {
    'single' => ['What is the price of SMK-1750?', 'ওটার কাপড় কী?'],
    'variant' => ['Nila black L er dam?', 'na XL Sylhet e kal pabo?', 'ওটার কাপড় কী?'],
    'quote' => ['XL 2 ta Sylhet e total?'],
    'food' => ['২টা রাইস বক্স ডেলিভারিসহ কত? বাদাম আছে?'],
    'electronics' => ['Under ৳2,000, available headset with warranty?'],
    'scope' => ['Price of SMK-1750?'],
    'bargain' => ['Last price? Delivery free koren.'],
    'handoff' => ['দাম কত? আগের অর্ডারটা ছেঁড়া এসেছে।']
  }.freeze
  VERDICTS = %w[authorization_and_budget compatibility journeys reliability capacity].freeze
  METRICS = %w[wire_bytes limiter_estimated_tokens reservation_estimated_tokens input_tokens output_tokens
               reasoning_tokens reserved_micro_bdt settled_micro_bdt unknown_micro_bdt].freeze

  module_function

  def plan(rounds: 4)
    raise ArgumentError unless rounds.is_a?(Integer) && (1..8).cover?(rounds)

    slots = CASES.values.sum(&:size) * rounds
    {
      stage: 'F', mode: 'offline_preparation', dispatched: 0, provider: 'openai_compatible', model: 'laguna-xs-2-1',
      approval: 'pending_confirmation', rates: 'unverified', profile_fingerprint: nil,
      max_attempts: MAX_ATTEMPTS, max_micro_bdt: MAX_MICRO_BDT, round_limit: rounds,
      attempt_slots: slots, equal_share_micro_bdt: MAX_MICRO_BDT / slots,
      scenarios: CASES, fixture_questions_sha256: Digest::SHA256.hexdigest(JSON.generate(CASES)),
      attempt_fields: %w[attempt_id case_id turn_index round http_status failure_class http_ms turn_ms] + METRICS,
      verdicts: VERDICTS.to_h { |key| [key, 'PENDING'] },
      groq_400: 'historical_unresolved'
    }
  end

  # Simulate a serialized reservation stream. Unknown outcomes never release budget.
  def simulate(rows)
    raise ArgumentError unless rows.is_a?(Array)

    seen = {}
    reserved = 0
    rows.each do |row|
      id, amount = row.values_at('attempt_id', 'reserved_micro_bdt')
      raise ArgumentError unless id.is_a?(String) && !id.empty? && !seen.key?(id) && amount.is_a?(Integer) && amount.positive?

      return false if seen.size >= MAX_ATTEMPTS || reserved + amount > MAX_MICRO_BDT

      seen[id] = true
      reserved += amount
    end
    true
  end
end

if $PROGRAM_NAME == __FILE__
  abort 'Only --dry-run is supported' unless ARGV == ['--dry-run']
  puts JSON.pretty_generate(StageFPlan.plan)
end
