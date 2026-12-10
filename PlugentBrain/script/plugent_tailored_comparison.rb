# frozen_string_literal: true

abort 'Use the isolated answer-quality database' unless ENV['POSTGRES_DATABASE'] == 'plugent_quality_stage'
abort 'Live provider must be disabled' if Plugent::Assistant::Gemini.new.configured?

class FictionalTailoredProvider
  def model
    Plugent::Assistant::Gemini::RATES.keys.first
  end

  def configured?
    true
  end

  def call(facts:, language:, mode:)
    output = case mode
             when :interpret then { intent: 'unknown' }
             when :compose then { opening: 'warm', order: (0...facts.fetch(:segments).size).to_a, advice: 'none' }
             when :tailored then plan(facts, language)
             end
    { output: JSON.generate(output), version: 'fake', input: 100, output_tokens: 20, thinking: 0 }
  end

  private

  def plan(facts, language)
    ids = facts.fetch(:facts).keys
    openings = facts.fetch(:allowed_frames)
    transition = language == 'en' ? openings.first : openings.find { |frame| frame.match?(/budget|বাজেট/i) }
    clauses = ids.each_with_index.map { |id, index| index.zero? ? "#{transition} {{#{id}}}" : "{{#{id}}}" }
    clauses += facts.fetch(:general_advice).first(1)
    { clauses: clauses, sources: ids }
  end
end

owner = User.find(1)
Plugent::ShopContext.with(account_id: 1, actor: owner, owner: true, write: true) do
  item = Plugent::CatalogueItem.find_or_initialize_by(account_id: 1, normalized_sku: 'demo-818')
  item.update!(name: 'Fictional coat alternative', sku: 'DEMO-818', kind: 'product', status: 'visible',
               price_mode: 'fixed', price_bdt: 700, stock: 5, category: 'shirts')
end
provider = FictionalTailoredProvider.new
cases = {
  comparison: 'How do P2-DHK-TAN and DEMO-818 compare if price matters most?',
  repair: 'What would a repair estimate for my mixer cost?',
  offer: 'Is there an Eid offer?',
  banglish: 'P2-DHK-TAN dam koto ar Banani DNCC delivery charge koto?',
  bangla: 'P2-DHK-TAN দাম কত আর বনানী ঢাকা উত্তর ডেলিভারি চার্জ কত?'
}
paths = [false, true]
cases.each do |kind, prompt|
  paths.each do |tailored|
    service = Plugent::Assistant::GroundedReply.new(account_id: 1, actor: owner, provider: provider, logger: Logger.new(IO::NULL))
    language = 'bn' if kind == :bangla
    result = service.call(message: prompt, customer_key: SecureRandom.uuid, model_replies: true, tailored_replies: tailored, language: language)
    text = result[:reply_text].to_s.tr('০১২৩৪৫৬৭৮৯', '0-9')
    factual = case kind
              when :comparison then text.include?('৳635') && text.include?('৳700') && text.include?('৳65')
              when :repair then result[:outcome] == 'would_handoff' && result[:sources].empty?
              when :offer then result[:sources].empty? && text.exclude?('৳')
              else text.include?('৳635') && text.include?('৳60') && result[:sources].size == 2
              end
    metrics = result.fetch(:metrics)
    raise "Failed factual check for #{kind}, tailored: #{tailored}" unless factual && metrics.fetch(:call_count) <= 1

    puts JSON.generate(case: kind, path: tailored ? 'tailored' : 'constrained', reply: result[:reply_text], factual: factual,
                       reason: result[:reason_code], latency_ms: metrics[:latency_ms], calls: metrics[:call_count],
                       questions: text.count('?'), human_review: 'pending')
  end
end
