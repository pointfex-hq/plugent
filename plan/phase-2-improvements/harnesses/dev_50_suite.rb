# frozen_string_literal: true

# On the test DB, select named development examples only. Never load evaluation fixtures.
require 'json'
require 'tempfile'
abort unless ENV['RAILS_ENV']=='test' && ENV['POSTGRES_DATABASE']=='plugent_test' &&
             ENV['PLUGENT_DISPOSABLE_STACK']=='1' && ENV['PLUGENT_RUN_LIVE_GROQ_SMOKE']!='true' &&
             %w[GROQ_API_KEY GEMINI_API_KEY PLUGENT_OPENAI_COMPATIBLE_API_KEY PLUGENT_LLM_PROFILES_JSON].all? { |key| ENV[key].to_s.empty? }

offline = ['answers the 4 exact price', 'answers the 4 availability', 'answers the 4 unconditional delivery', 'defers all 8 negative']
# Component anchors for C01-C14 in order. Complement with the separate worker trace.
anchors = [
  'refreshes XL price and stock', 'remembers an accepted budget clarification',
  'accepts only the corrected XL quote', 'retains an explicit accepted quantity',
  'appends explicit allergen uncertainty', 'appends explicit warranty uncertainty',
  'rejects foreign catalogue IDs', 'blocks stale publication when',
  'rejects an unsupported promise without', 'suppresses replies after a complaint',
  'commits waiting once', 'answers verified offline queries',
  'injects shop persona with untrusted delimiter', 'verifies real-Redis turn cancellation'
]
extra = [
  'keeps dismissed knowledge gaps closed', 'isolates conversation history across shops',
  'rejects preview photos before and after setup', 'suppresses cached suggestions',
  'captures deduplicated knowledge gaps', 'returns a safe item clarification',
  'establishes fresh quote-only XL', 'replaces L with quote-only XL',
  'preserves newer accepted memory', 'blocks stale quote total',
  'withholds offline delivery fee', 'prevents overspending the last budget slot',
  'retains unknown spend conservatively', 'evaluates dispatch_guard inside',
  'enforces PostgreSQL RLS across two shops', 'fences stale worker generations'
]
patterns = offline + anchors + extra
Tempfile.create('dev-results') do |file|
  file.close
  ok = system('bundle', 'exec', 'rspec', 'spec/services/plugent', 'spec/requests/api/v1/accounts/plugent',
              '-E', patterns.map { |text| Regexp.escape(text) }.join('|'), '--format', 'json', '--out', file.path)
  results = JSON.parse(File.read(file.path))
  groups = patterns.each_with_index.map do |pattern, n|
    examples = results.fetch('examples').select { |ex| ex['description'].include?(pattern) }
    key = n < 4 ? "offline-#{n+1}" : n < 18 ? format('C%02d', n-3) : format('S%02d', n-17)
    { id: key, cases: n < 4 ? [4, 4, 4, 8][n] : 1, example: pattern,
      matches: examples.size, pass: examples.one? && examples.first['status']=='passed' }
  end
  passed = ok && groups.all? { |g| g[:pass] } && results['examples'].size==patterns.size
  puts JSON.generate(groups: groups, cases: groups.sum { |g| g[:cases] }, pass: passed, live: false)
  exit 1 unless passed
end
