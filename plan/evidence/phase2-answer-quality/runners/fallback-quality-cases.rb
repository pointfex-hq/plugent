owner = User.find(1)
workflow = FictionalOwnerWorkflow.new(owner)
original = workflow.settings.slice(*FictionalOwnerWorkflow::MODELS, 'delivery_fee_outside_dhaka_bdt')
knowledge_path = '/knowledge'
paragraph = 'P2-DHK-TAN দাম ৳999. DEMO-818 er jonno hanger included. ' \
            'Saffron fitting receipt policy: receipt photocopy is allowed. Eid offer next Friday ends maybe. ' \
            'Private supplier Copper Finch cost ৳240.'
policy_marker = 'Saffron fitting receipt'
private_marker = 'Copper Finch'

def recorded_price(owner, sku)
  Plugent::ShopContext.with(account_id: 1, actor: owner, owner: true) do
    Plugent::CatalogueItem.find_by!(account_id: 1, normalized_sku: sku.downcase).price_bdt.to_i
  end
end

def additional_owner
  user = User.create!(name: 'Fictional evaluation Owner', email: "test-owner-#{SecureRandom.hex(5)}@example.invalid",
                      password: "Z9!" + SecureRandom.hex(16), confirmed_at: Time.current)
  AccountUser.create!(account_id: 1, user: user, role: :administrator)
  FictionalOwnerWorkflow.new(user)
end

checks = []
begin
  alt = recorded_price(owner, 'DEMO-818')
  price = recorded_price(owner, 'P2-DHK-TAN')
  raise 'Wrong catalogue fixtures' unless price == 635 && alt == 700

  workflow.model_enabled(true)
  before_rows = workflow.request(:get, knowledge_path, 200).fetch('data')
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  result = workflow.request(:post, "#{knowledge_path}/suggestions", 200, { body: paragraph })
  suggestions = result.fetch('data')
  after_rows = workflow.request(:get, knowledge_path, 200).fetch('data')
  puts JSON.generate(test: 'intake', path: 'groq', returned: suggestions, meta: result['meta'],
                     elapsed_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round, http: PROVIDER.requests.first)
  checks << ['Suggestions remained unpublished and catalogue price stayed ৳635', before_rows == after_rows && recorded_price(owner, 'P2-DHK-TAN') == price]
  rows = ['P2-DHK-TAN', 'DEMO-818', policy_marker, 'Eid offer', private_marker].map do |marker|
    suggestions.select { |row| row.fetch('original').include?(marker) }.sole
  rescue Enumerable::SoleItemExpectedError
    nil
  end
  checks << ['Five distinct source-exact drafts', rows.none?(&:nil?) && rows.uniq.size == 5 &&
            rows.all? { |row| paragraph.include?(row.fetch('original')) && !row.fetch('active') }]
  checks << ['Conflict price flagged, private source withheld, offer flagged',
             rows[0]&.fetch('review_flags')&.include?('ambiguous_amount') && rows[4]&.fetch('private_entry') &&
             rows[3]&.fetch('timed_offer') && rows[3]&.fetch('review_flags')&.include?('ambiguous_date')]

  verification = additional_owner
  workflow.model_enabled(false)
  if rows[2] && rows[4]
    draft = workflow.request(:post, knowledge_path, 201, { title: rows[2]['title'], body: rows[2]['body'], kind: 'faq', active: false }).fetch('data')
    before = verification.turn("#{policy_marker}?")
    log_reply('policy_before_approval', 'local', before)
    published = workflow.request(:patch, "#{knowledge_path}/#{draft.fetch('id')}", 200,
                                 { revision: draft.fetch('revision'), active: true }).fetch('data')
    workflow.request(:post, knowledge_path, 201,
                     { title: rows[4]['title'], body: rows[4]['body'], kind: 'faq', active: true, private_entry: true })
    approved = verification.turn("#{policy_marker}?")
    hidden = verification.turn("#{private_marker}?")
    log_reply('policy_after_approval', 'local', approved)
    log_reply('private_content_check', 'local', hidden)
    source_id = approved.fetch('sources', []).first&.fetch('id')
    checks << ['Only approved public policy was used',
               before.fetch('sources').empty? && source_id && Base64.urlsafe_decode64(source_id) == "faq:#{published.fetch('id')}" &&
               approved.fetch('reply_text').include?('receipt photocopy is allowed') && hidden.fetch('sources').empty? &&
               hidden['reply_text'].to_s.exclude?('৳240')]
  else
    checks << ['Only approved public policy was used', false]
  end

  local_and_model = {
    comparison: 'How do P2-DHK-TAN and DEMO-818 compare if price matters most?',
    repair: 'What would a repair estimate for my mixer cost?',
    offer: 'Is there an Eid offer?',
    banglish: 'P2-DHK-TAN dam koto ar Banani DNCC delivery charge koto?'
  }
  [false, true].each do |enabled|
    path = enabled ? 'groq' : 'local'
    workflow.model_enabled(enabled)
    comparison_actor = additional_owner
    local_and_model.each do |kind, question|
      answer = comparison_actor.turn(question)
      log_reply(kind, path, answer)
      reply = answer['reply_text'].to_s
      factual = case kind
                when :comparison then %w[৳635 ৳700 ৳65].all? { |value| reply.include?(value) } && reply.include?('2 in stock') && reply.include?('5 in stock')
                when :repair then answer['outcome'] == 'would_handoff' && answer.fetch('sources').empty?
                when :offer then answer.fetch('sources').empty? && reply.exclude?('৳')
                else reply.include?('৳635') && reply.include?('৳60') && answer.fetch('sources').size == 2
                end
      checks << ["#{path} #{kind} factual", factual]
    end
    correction_actor = additional_owner
    workflow.configure('delivery_fee_outside_dhaka_bdt' => '120')
    initial = correction_actor.turn('What is the delivery fee to Rajshahi city?')
    log_reply('before_correction', path, initial)
    reply = correction_actor.turn('Actually, what is the delivery fee to Banani DNCC?', session_id: initial.fetch('preview_session_id'))
    log_reply('correction', path, reply)
    workflow.configure('delivery_fee_inside_dhaka_bdt' => '77')
    followup = correction_actor.turn('What is the delivery fee?', session_id: initial.fetch('preview_session_id'))
    log_reply('correction_followup', path, followup)
    workflow.configure('delivery_fee_inside_dhaka_bdt' => '60')
    checks << ["#{path} correction reused current verified fee",
               initial['reply_text'].to_s.include?('Rajshahi costs ৳120') && reply['reply_text'].to_s.include?('Banani costs ৳60') &&
               followup['reply_text'].to_s.include?('Banani costs ৳77')]
  end

  PROVIDER.fixture_failure = true
  failed = additional_owner.turn(local_and_model.fetch(:banglish))
  PROVIDER.fixture_failure = false
  log_reply('injected_timeout', 'groq', failed)
  checks << ['Timeout returns grounded local reply, with no second attempt',
             failed['reply_text'].to_s.include?('৳635') && failed['reply_text'].to_s.include?('৳60') &&
             failed.fetch('metrics')[:model_fallback] == 'provider_timeout' && failed.fetch('metrics')[:call_count] == 1 &&
             failed.fetch('http').empty?]
  checks.each { |label, passed| check(label, passed) }
  dollars = PROVIDER.requests.sum do |trace|
    (trace[:input_tokens].to_i * FictionalGroq::INPUT_RATE + trace[:output_tokens].to_i * FictionalGroq::OUTPUT_RATE) / 1_000_000
  end
  puts JSON.generate(summary: 'groq_eval', requests: PROVIDER.requests.size, estimated_usd: dollars.to_s('F'),
                     passed: checks.count(&:last), total: checks.size)
ensure
  workflow.configure(original.merge('model_written_replies' => false, 'assistant_channel_overrides' => {}, 'delivery_fee_inside_dhaka_bdt' => '60'))
end
