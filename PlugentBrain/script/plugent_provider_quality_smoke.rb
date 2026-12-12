# frozen_string_literal: true

abort 'Use the isolated fictional answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
abort 'Smoke requires one selected provider' if ENV['PLUGENT_FALLBACK_PROVIDER'].present?

provider = Plugent::Assistant::ProviderRouter.configured
abort 'Selected provider is unavailable in this runtime' unless provider.configured?

result = Plugent::Assistant::GroundedReply.new(account_id: 1, actor: User.find(1), provider: provider).call(
  message: 'P2-DHK-TAN dam koto ar Banani DNCC delivery charge koto?',
  customer_key: SecureRandom.uuid, model_replies: true, tailored_replies: true
)
metrics = result.fetch(:metrics)
reply = result[:reply_text].to_s
validated = result[:reason_code] == 'model_tailored' && reply.include?('৳635') && reply.include?('৳60') &&
            metrics[:call_count] == 1
puts JSON.generate(model: provider.model, validated: validated, reason: result[:reason_code],
                   reply: reply, call_count: metrics[:call_count], latency_ms: metrics[:latency_ms],
                   estimated_cost_bdt: metrics[:estimated_cost_bdt], failure: metrics[:model_fallback],
                   attempts: metrics.dig(:provider, :attempts))
exit(validated ? 0 : 1)
