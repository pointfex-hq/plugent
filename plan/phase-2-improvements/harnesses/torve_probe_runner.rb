# frozen_string_literal: true

# Cost envelope simulator only. No network transport, credentials, or independent cases.
require 'json'
abort 'Only --dry-run [F|G [reservations.json]] is supported' unless ARGV.shift == '--dry-run' && ARGV.length <= 2
caps = { 'F' => 100, 'G' => 300 }
stage = ARGV.shift
abort 'Unknown stage' if stage && !caps.key?(stage)
rows = ARGV.empty? ? [] : JSON.parse(File.read(ARGV.first))
abort 'Supply positive integer micro-BDT per attempted dispatch, including retries' unless rows.is_a?(Array) &&
                                                                                           rows.all? { |r| r.is_a?(Integer) && r.positive? }
failed = false
caps.each do |name, limit|
  next if stage && stage != name

  allowed = rows.length <= limit && rows.sum <= limit * 1_000_000
  failed ||= !allowed
  puts JSON.generate(stage: name, model: 'laguna-xs-2-1', max_attempts: limit, max_bdt: limit,
                     planned_attempts: rows.length, planned_micro_bdt: rows.sum, within_cap: allowed, dispatched: 0)
end
exit 1 if failed
