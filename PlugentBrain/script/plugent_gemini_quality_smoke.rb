# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'

provider = Plugent::Assistant::Gemini.new
abort 'Missing Gemini key or supported model' unless provider.configured?

tailor = Plugent::Assistant::TailoredReply.new(question: 'What is the fictional desk price?', language: 'en')
segments = ['The fictional desk costs ৳500.']
begin
  result = provider.call(facts: tailor.request(segments), language: 'en', mode: :tailored)
rescue Plugent::Assistant::Gemini::Error => e
  puts JSON.generate(model: provider.model, outcome: e.message, calls: 1,
                     latency_ms: e.telemetry[:total_ms], http_status: e.telemetry[:http_status])
  exit 1
end
reply = tailor.render(result[:output], segments)
puts JSON.generate(model: provider.model, outcome: reply ? 'validated' : 'invalid_output',
                   latency_ms: result.dig(:telemetry, :total_ms), calls: 1, reply: reply)
abort 'Gemini response did not pass validation' unless reply
