# frozen_string_literal: true

# Synthetic-only Gemini benchmark. Run with private server environment variables.
require 'bigdecimal'
require 'json'
require 'logger'

module Plugent
  module Assistant
  end
end

# Standalone execution uses the same adapter as Rails.
require 'active_support/core_ext/object/blank'
require_relative '../app/services/plugent/assistant/model_contract'
require_relative '../app/services/plugent/assistant/provider_prompts'
require_relative '../app/services/plugent/assistant/provider_adapter'
require_relative '../app/services/plugent/assistant/gemini'

class P203Latency
  WORKERS = 3
  REQUESTS = 100

  def run
    if ENV['P203_SAMPLE_COUNT']
      count = Integer(ENV.fetch('P203_SAMPLE_COUNT'), 10)
      spacing = Integer(ENV.fetch('P203_MIN_INTERVAL_SECONDS'), 10)
      abort 'Invalid throttle' unless count.between?(1, 100) && spacing >= 15

      provider = Plugent::Assistant::Gemini.new(logger: Logger.new(File::NULL))
      abort 'Gemini key and model are required' unless provider.configured?
      count.times do |index|
        sleep(spacing) if index.positive?
        row = measure(provider, index)
        puts JSON.generate(row)
        $stdout.flush
        break if row[:http_status] == 429
      end
      return
    end

    pending = Queue.new
    REQUESTS.times { |index| pending << index }
    results = Queue.new
    threads = Array.new(WORKERS) do
      Thread.new do
        provider = Plugent::Assistant::Gemini.new(logger: Logger.new(File::NULL))
        abort 'Gemini key and model are required' unless provider.configured?

        loop do
          index = pending.pop(true)
          results << measure(provider, index)
        rescue ThreadError
          break
        end
      end
    end
    threads.each(&:value)
    REQUESTS.times.map { results.pop }.sort_by { |row| row[:index] }.each { |row| puts JSON.generate(row) }
  end

  private

  def measure(provider, index)
    mode = index.even? ? :wording : :extract
    count = 50 + (index % 31)
    references = Array.new(count) do |n|
      "Reference #{n + 1}. A fictional retailer stocks blue cotton shirts. Collection and delivery are described in the published catalogue. Check current sizes before quoting stock. Other records describe store hours and exchanges."
    end
    facts = if mode == :wording
              { price_bdt: '650.00', stock: 4, description: 'Blue cotton shirt', synthetic_context: references }
            else
              { text: 'Bhai, oi blue cotton shirt-er daam ta bolben?', synthetic_context: references }
            end
    response = provider.call(facts: facts, language: 'banglish', mode: mode)
    output = JSON.parse(response.fetch(:output).to_s)
    field = mode == :wording ? 'style' : 'intent'
    valid = output.is_a?(Hash) && output.keys == [field] &&
            (mode == :wording ? %w[direct warm].include?(output[field]) : output[field] == 'price')
    { index: index, mode: mode, valid: valid, **response.fetch(:telemetry) }
  rescue Plugent::Assistant::Gemini::Error => e
    { index: index, mode: mode, valid: false, reason: e.message, **e.telemetry }
  rescue JSON::ParserError
    { index: index, mode: mode, valid: false, reason: 'invalid_output', **response.fetch(:telemetry) }
  end
end

P203Latency.new.run
