# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::TerminalPlan do
  let(:context) { instance_double(Plugent::AssistantContext, account_id: 17) }
  let(:message) { 'Suggest something in cotton' }
  let(:language) { 'en' }
  let(:tone) { 'friendly' }
  let(:history) { [] }
  let(:limits) { Plugent::Assistant::Agent::Limits.from_env }
  let(:plan) { new_turn }
  let(:item) do
    { id: 9, revision: 4, name: 'Loom shirt', price_mode: 'fixed', price_bdt: '80.00', stock: 341, stock_state: 'in_stock',
      custom_fields: { 'material' => '100% Cotton' }, variants: [{ id: 3, revision: 2, options: { 'size' => 'L' },
                                                                   price_bdt: nil, effective_price_bdt: '80.00', stock_state: 'unknown' }] }
  end
  let(:details) do
    { ok: true, data: { found: true, item: item }, sources: [{ id: 9, revision: 4, kind: 'catalogue_item' }] }
  end

  context 'with an unselected Stage F quote' do
    let(:message) { 'XL 2 ta Sylhet e total?' }

    it 'asks for the missing product instead of repeating a known locality' do
      expect(render({ mode: 'clarify', question: 'location', text: 'Which area?' }, tools: 0)).to be_nil
      expect(render({ mode: 'clarify', question: 'item', text: 'Which item?' }, tools: 0)).to include(reason_code: 'clarify_item')
    end

    it 'does not turn a missing or ambiguous locality into a product question' do
      ['XL 2 ta total?', 'XL 2 ta Savar e total?', 'Delivery fee to Sylhet?', 'XL 2 ta Sylhet or Banani?'].each do |input|
        allow(self).to receive(:message).and_return(input)
        expect(render({ mode: 'clarify', question: 'location', text: 'Which area?' }, turn: new_turn, tools: 0)).to include(reason_code: 'clarify_location')
      end
    end
  end

  it 'checks a premature clarification against the SKU and then the accepted item for stock' do
    state = {}
    record = item.merge(sku: 'ZX-71', total_variants: 0, variants: [])
    ['ZX-71 er dam koto?', 'Eta stock e ache?'].each_with_index do |question, index|
      current = described_class.new(context: context, messages: [Plugent::Assistant::ProviderContract.user_message(question)],
                                    language: 'banglish', limits: limits, session_state: state)
      reader = Plugent::Assistant::Agent::EvidenceRecovery.new(question, state)
      ref = reader.clarification_ref do |calls, messages|
        expect(calls.first.arguments).to eq(index.zero? ? { 'sku' => 'zx-71' } : { 'item_id' => item[:id] })
        data = current.evidence.attach('get_product_details', details.merge(data: { found: true, item: record }),
                                       account_id: 17, byte_limit: 4096)
        messages << Plugent::Assistant::ProviderContract.tool_message(tool_call_id: 'local', name: 'get_product_details', content: data.to_json)
        nil
      end
      expect(ref).to start_with(index.zero? ? 'price:' : 'availability:')
      result = render_raw("GROUNDED: #{ref}", turn: current)
      state = Plugent::Assistant::Agent::SessionContext.next_state(previous: state, message: question, result: result,
                                                                  observed: result[:observed], policy_revision: 1)
      expect(state.dig('selected_item', 'id')).to eq(item[:id])
    end
  end

  it 'uses the selected item and a shop-defined field for a follow-up without trusting model prose' do
    state = { 'selected_item' => { 'id' => item[:id] } }
    key = "f_#{'a' * 32}"
    record = item.merge(total_variants: 0, variants: [], field_labels: { key => 'Surface Finish' }, custom_fields: { key => 'Matte' })
    reader = Plugent::Assistant::Agent::EvidenceRecovery.new('Eta ki finish?', state)
    ref = reader.clarification_ref do |calls, messages|
      expect(calls.first.arguments).to eq('item_id' => 9)
      data = plan.evidence.attach('get_product_details', details.merge(data: { found: true, item: record }), account_id: 17, byte_limit: 4096)
      messages << Plugent::Assistant::ProviderContract.tool_message(tool_call_id: 'local', name: 'get_product_details', content: data.to_json)
      nil
    end
    expect(render_raw({ refs: [ref] }.to_json)[:reply_text]).to include('Surface Finish', 'Matte')
    expect(render_raw({ refs: [ref], text: 'Free delivery' }.to_json)).to be_nil
    expect(render_raw([ref].to_json, turn: new_turn)).to be_nil
  end

  it 'recovers the published assembly field for the accepted item rather than returning stock' do
    key = "f_#{'b' * 32}"
    record = item.merge(total_variants: 0, variants: [], field_labels: { key => 'Assembly' },
                        custom_fields: { key => 'Fully assembled' })
    payload = plan.evidence.attach('get_product_details', details.merge(data: { found: true, item: record }),
                                   account_id: 17, byte_limit: 4096)
    read = Plugent::Assistant::ProviderContract.tool_message(tool_call_id: 'local', name: 'get_product_details', content: payload.to_json)
    state = { 'selected_item' => { 'id' => item[:id] } }
    reader = Plugent::Assistant::Agent::EvidenceRecovery.new('Eta assemble korte hobe?', state)
    ref = reader.detail_ref(read)

    reply = plan.verified_selection([ref])
    expect(reply[:reply_text]).to include('Assembly', 'Fully assembled')
    expect(reply[:sources]).to contain_exactly(hash_including(fields_used: [key]))
  end

  context 'with open-ended shop fields' do
    let(:message) { 'ZX-71 price and kiln temperature? Can you engrave it?' }

    it 'restores an explicitly named published attribute omitted from a price selection' do
      key = "f_#{'a' * 32}"
      record = item.merge(sku: 'ZX-71', total_variants: 0, variants: [], field_labels: { key => 'Kiln temperature' },
                          custom_fields: { key => '900 C' })
      price = attach(details.merge(data: { found: true, item: record })).find { |claim| claim['kind'] == 'price' }
      result = render({ mode: 'grounded', parts: [{ ref: price['ref'] }] })
      expect(result[:reply_text]).to include('80.00', 'Kiln temperature', '900 C')
      expect(result[:sources].first[:fields_used]).to contain_exactly('price_bdt', key)
    end

    it 'rejects invented gap descriptions and broad affirmations' do
      record = item.merge(sku: 'ZX-71', total_variants: 0, variants: [])
      price = attach(details.merge(data: { found: true, item: record })).find { |claim| claim['kind'] == 'price' }
      [{ gap: 'free gift' }, { gap: 'grave' }, { gap: false }, { text: 'Yes!' }].each do |part|
        expect(render({ mode: 'grounded', parts: [{ ref: price['ref'] }, part] })).to be_nil
      end
    end
  end

  context 'with published vocabulary from unrelated sellers' do
    let(:key) { "f_#{'e' * 32}" }

    it 'checks complete labels, units and overlapping names without answering from a substring' do
      vocabulary = Plugent::Assistant::Agent::PublishedVocabulary
      labels = { 'a' => 'Finish', 'b' => 'Surface finish', 'c' => 'Width · cm' }
      expect(vocabulary.requested_fields('Surface finish and width?', labels)).to contain_exactly('b', 'c')
      expect(vocabulary.requested_fields('Unfinished', labels)).to be_empty
      expect(vocabulary.requested_fields('Width', labels.merge('d' => 'WIDTH'))).to be_empty
    end

    it 'retains independent seller attributes and flags an omitted request even after a follow-up' do
      ['Weave', 'Connector', 'Texture', 'Spice level', 'Filling', 'Seat depth', 'Purity', 'Edition', 'Revisions', 'Wrapping'].each do |label|
        turn = described_class.new(context: context, language: 'en', limits: limits, session_state: { selected_item: { id: 9 } },
                                   messages: [Plugent::Assistant::ProviderContract.system_message('test'),
                                              Plugent::Assistant::ProviderContract.user_message("Price? #{label}? Any other conditions?")])
        record = item.merge(total_variants: 0, variants: [], field_labels: { key => label }, custom_fields: { key => 'Sample' })
        read = turn.evidence.attach('get_product_details', details.merge(data: { found: true, item: record }), account_id: 17, byte_limit: 4096)
        price = read[:claims].find { |claim| claim['kind'] == 'price' }
        answer = render_raw("GROUNDED: #{price['ref']}", turn: turn)
        expect(answer[:reply_text]).to include(label, 'Sample', 'remaining details')
        expect(answer[:unresolved_count]).to eq(1)
        expect(answer[:sources].sole[:fields_used]).to contain_exactly('price_bdt', key)
      end
    end

    it 'binds option prices to the requested value across multilingual shops' do
      ['Archival matte', 'গোলাপ জল', 'খসড়া', 'Studio'].each do |value|
        record = item.merge(total_variants: 2, option_labels: { key => 'Format' }, variants: [
                              { id: 81, revision: 1, options: { key => value }, effective_price_bdt: '400.00', stock_state: 'in_stock' },
                              { id: 82, revision: 1, options: { key => 'Standard' }, effective_price_bdt: '200.00', stock_state: 'out_of_stock' }
                            ])
        result = render_with_question(question: "#{value} price?", language_code: 'en', tool: 'get_product_details',
                                      payload: details.merge(data: { found: true, item: record }),
                                      grounded: lambda { |claims|
                                        price = claims.select { |claim| claim['kind'] == 'price' }.sole
                                        "GROUNDED: #{price['ref']}"
                                      })
        expect(result[:reply_text]).to include(value, '400.00')
        expect(result[:reply_text]).not_to include(key, '200.00')
      end
    end
  end

  it 'keeps model phrasing with a verified fact and rejects unsupported additions' do
    price = attach.find { |entry| entry['kind'] == 'price' && !entry['item_id'] }
    parts = [{ ref: price['ref'] }, { text: 'Would you like another option?' }]
    expect(render({ mode: 'grounded', parts: parts })[:reply_text]).to include('৳80.00', 'Would you like another option?')
    ['We guarantee free delivery today.', 'Only 5 left.', 'The price is ৳10.'].each do |claim|
      expect(render({ mode: 'grounded', parts: [parts.first, { text: claim }] })).to be_nil
    end
    expect(render({ mode: 'grounded', parts: parts }, turn: new_turn)).to be_nil
  end

  it 'accepts owner referrals but rejects invented commitments and completed handoffs' do
    ['Please ask the shop owner.', 'Dokaner malik-er sathe check korun.', 'দোকানের মালিকের সাথে কথা বলুন।'].each do |text|
      expect(render({ mode: 'unavailable', text: text })).to include(reply_text: text, sources: [])
    end
    ['I contacted the shop owner.', 'I will notify the owner.', 'The shop owner guarantees free delivery.'].each do |text|
      expect(render({ mode: 'unavailable', text: text })).to be_nil
    end
  end

  it 'accepts nonfactual uncertainty after reads without admitting appended claims' do
    text = 'I’m not sure about that. Please check with the owner.'
    [text, { mode: 'direct', text: text }.to_json, { parts: [{ text: text }] }.to_json].each do |raw|
      expect(render_raw(raw, tools: 4)).to include(reply_text: text, sources: [], reason_code: 'evidence_unavailable')
    end
    expect(render({ mode: 'unavailable', text: 'Yes, we can customize it.' })).to be_nil
    ['I am not sure. We do this for free.', 'I am not sure, but we can do it.', 'I cannot confirm. It costs 300 BDT.'].each do |reply|
      expect(render_raw(reply, tools: 4)).to be_nil
    end
  end

  it 'checks all lines of a multiline uncertainty reply and blocks an unsupported second assertion' do
    wording = "I’m not certain about that.\nPlease check with the owner."
    expect(render({ mode: 'unavailable', text: wording })).to include(reply_text: wording, sources: [])
    expect(render({ mode: 'unavailable', text: "#{wording}\nWe guarantee delivery." })).to be_nil
    expect(plan.rejection_stage).to eq(:seller_claim)
  end

  context 'with provider formatting differences' do
    it 'accepts a wrapped verified reference but rejects extra claims or a fabricated reference' do
      ref = attach.first.fetch('ref')
      expect(render_raw("```text\ngrounded: #{ref}\n```")).to include(outcome: 'answer')
      expect(render_raw("GROUNDED: #{ref} plus free shipping")).to be_nil
      expect(render_raw('GROUNDED: invented')).to be_nil
      expect(plan.rejection).to eq(:unverified_plan)
    end

    it 'repairs a prose-only tool response once using the same evidence and respects the round cap' do
      ref = attach.first.fetch('ref')
      expect(render_raw('Unsupported wording')).to be_nil
      engine = Plugent::Assistant::Agent::Orchestrator.allocate
      engine.instance_variable_set(:@limits, limits)
      trace = Struct.new(:rounds, :tool_calls, :remaining_seconds).new(2, 1, 5)
      contract = Plugent::Assistant::ProviderContract
      messages = [contract.system_message('rules'), contract.user_message(message)]
      answer = instance_double(contract::Response, content: "GROUNDED: #{ref}", finish_reason: 'stop', tool_calls?: false)
      expect(engine).to receive(:execute_model_round).once.with(anything, 5, trace, context, final_only: true, selectable: true).and_return(answer)
      expect(engine.send(:repair_output, plan, messages, trace, context)).to include(outcome: 'answer')
      trace.rounds = limits.max_model_rounds
      expect(engine.send(:repair_output, plan, messages, trace, context)).to be_nil
    end

    it 'preserves natural social text but refuses commercial prose after a tool' do
      allow(self).to receive(:message).and_return('hello')
      expect(render_raw('Hello there!', tools: 0)).to include(reply_text: 'Hello there!')
      expect(render_raw('It costs 99 BDT')).to be_nil
      expect(plan.rejection).to eq(:unrecognized_format)
    end
  end

  def new_turn
    messages = [Plugent::Assistant::ProviderContract.system_message('test'), *history, Plugent::Assistant::ProviderContract.user_message(message)]
    described_class.new(context: context, language: language, messages: messages, limits: limits, tone: tone)
  end

  def attach(payload = details, tool: 'get_product_details', account: 17)
    plan.evidence.attach(tool, payload, account_id: account, byte_limit: 4096).fetch(:claims, [])
  end

  def render_raw(raw, turn: plan, tools: 1)
    response = instance_double(Plugent::Assistant::ProviderContract::Response, content: raw, finish_reason: 'stop')
    turn.render(response, tool_calls: tools)
  end

  def render(body, turn: plan, tools: 1)
    render_raw(body.to_json, turn: turn, tools: tools)
  end

  describe 'verified price with an unknown delivery date' do
    let(:message) { 'What is the price and when will delivery arrive?' }

    {
      'en' => ['costs ৳80.00', 'can’t confirm the delivery date'],
      'banglish' => ['dam ৳80.00', 'confirm korte parchi na'],
      'bn' => ['দাম ৳80.00', 'তারিখ নিশ্চিত করতে পারছি না']
    }.each do |locale, phrases|
      context "with #{locale} wording" do
        let(:language) { locale }

        it 'uses only the verified price and server-authored uncertainty', :aggregate_failures do
          price = attach.find { |claim| claim['kind'] == 'price' && !claim['item_id'] }
          result = render_raw("SUMMARY: #{price['ref']} | delivery_eta")
          expect(result).to include(outcome: 'answer', language: locale)
          expect(result[:reply_text]).to include(*phrases)
          expect(result[:sources]).to include(hash_including(id: 9, revision: 4))
          expect(render_raw("SUMMARY: #{price['ref']} | delivery_eta — guaranteed tomorrow")).to be_nil
          expect(render_raw('SUMMARY: forged-ref | delivery_eta')).to be_nil
          expect(render_raw("SUMMARY: #{price['ref']}, #{price['ref']} | delivery_eta")).to be_nil
          expect(render_raw("SUMMARY: #{price['ref']} | delivery_eta", turn: new_turn)).to be_nil
        end
      end
    end

    it 'rejects catalogue labels containing an unverified delivery promise' do
      item[:name] = 'Your order will be delivered tomorrow'
      price = attach.find { |claim| claim['kind'] == 'price' && !claim['item_id'] }
      expect(render_raw("SUMMARY: #{price['ref']} | delivery_eta")).to be_nil
    end
  end

  it 'grounds explicitly typed warranty and serving counts without inferring missing fields', :aggregate_failures do
    item[:custom_fields].merge!('warranty_months' => 12, 'portion' => '2 servings', 'allergens' => 'unverified')
    claims = attach.index_by { |entry| entry.fetch('kind') }
    result = render_raw("GROUNDED: #{claims.fetch('warranty_months').fetch('ref')}, #{claims.fetch('portion').fetch('ref')}")
    expect(result[:reply_text]).to include('Warranty: 12 months', 'Portion: 2 servings')
    expect(result[:sources]).to include(hash_including(fields_used: %w[warranty_months portion]))
    expect(claims).not_to have_key('allergens')

    item[:revision] += 1
    details[:sources].first[:revision] = item[:revision]
    item[:custom_fields].merge!('warranty_months' => 'lifetime', 'portion' => '2')
    expect(attach.pluck('kind')).not_to include('warranty_months', 'portion')
  end

  context 'with an expiring calculator proposal' do
    let(:message) { '2 AA-93 to Sylhet total?' }
    let(:offer_end) { 1.minute.from_now.to_i }
    let(:calculator) do
      { ok: true, sources: [{ kind: 'catalogue_item', id: 9, revision: 4, label: 'Loom', fields_used: ['price_bdt'] }],
        data: { subtotal_bdt: '160.00', delivery_fee_bdt: '60.00', discount_bdt: '16.00', total_bdt: '204.00',
                lines: [{ item_id: 9, quantity: 2, unit_price_bdt: '80.00', subtotal_bdt: '160.00' }] },
        internal_meta: { account_id: 17, location: 'Sylhet', offer: 8, offer_expires_at: offer_end,
                         items: [{ id: 9, revision: 4, name: 'Loom', sku: 'AA-93' }], variants: [] } }
    end

    it 'exposes only a selected current quote and caps the simulation at offer expiry' do
      claim = attach(calculator, tool: 'calculate_quote').sole
      result = render_raw("GROUNDED: #{claim['ref']}")
      expect(result[:quote_preview]).to include(state: 'ready', total_bdt: '204.00', expires_at: offer_end, location: 'sylhet')
      expect(result.dig(:quote_preview, :lines).sole).to include(quantity: 2, sku: 'AA-93', unit_price_bdt: '80.00')
      expect(result[:observed].keys).not_to include(:quote_preview, :total_bdt)
      expect(plan.verified_quote[:quote_preview]).to eq(result[:quote_preview])
      expect(render_raw('GROUNDED: forged')).to be_nil
    end

    it 'withholds the final total for an unresolved offer' do
      calculator[:data].merge!(offer_unresolved: true, total_bdt: nil)
      claim = attach(calculator, tool: 'calculate_quote').sole
      preview = render_raw("GROUNDED: #{claim['ref']}")[:quote_preview]
      expect(preview[:state]).to eq('offer')
      expect(preview).not_to have_key(:total_bdt)
    end
  end

  it 'grounds quote totals and rejects the quote after a newer price revision is observed', :aggregate_failures do
    payload = {
      ok: true, data: { subtotal_bdt: '3100.00', delivery_fee_bdt: '120.00', total_bdt: '3220.00' },
      sources: [{ id: 9, revision: 4, kind: 'catalogue_item', fields_used: %w[price_bdt stock] },
                { id: 3, revision: 1, kind: 'business_setting', fields_used: ['delivery_fee_bdt'] }]
    }
    quote = attach(payload, tool: 'calculate_quote').sole
    result = render_raw("GROUNDED: #{quote['ref']}")
    expect(result[:reply_text]).to include('Subtotal ৳3100.00', 'Delivery ৳120.00', 'Total ৳3220.00')
    expect(result[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'business_setting')
    summary = render_raw("SUMMARY: #{quote['ref']} | delivery_eta")
    expect(summary[:reply_text]).to include('Total ৳3220.00', 'can’t confirm the delivery date')

    item[:revision] = 5
    details[:sources].first[:revision] = 5
    attach(details)
    expect(render_raw("GROUNDED: #{quote['ref']}")).to be_nil
  end

  describe 'objections and seller tone' do
    tones = %w[friendly professional].freeze
    {
      'en' => ['too expensive', 'free delivery'],
      'banglish' => ['delivery free koren', 'free delivery'],
      'bn' => ['দাম বেশি', 'ফ্রি ডেলিভারি']
    }.each do |locale, (question, phrase)|
      context "with #{locale}" do
        let(:language) { locale }
        let(:message) { question }

        tones.each do |setting|
          context "with #{setting} tone" do
            let(:tone) { setting }

            it 'limits promises and preserves grounded pricing', :aggregate_failures do
              text = render_raw('OBJECTION', tools: 0)[:reply_text]
              expect(text).to include(phrase)
              expect(text).not_to match(/৳|[0-9]/)
              empathy = Plugent::Assistant::Agent::ReplyRealizer::EMPATHY.fetch(locale)
              expect(text.start_with?(empathy)).to eq(setting == 'friendly')

              price = attach.find { |entry| entry['kind'] == 'price' && !entry['item_id'] }
              result = render_raw("SUMMARY: #{price['ref']} | delivery_eta")
              expect(result[:reply_text]).to include('৳80.00')
              expect(result[:sources]).to include(hash_including(id: 9, revision: 4))
            end
          end
        end
      end
    end

    context 'when the buyer asks for a last price' do
      let(:message) { 'last price?' }

      it 'states the offer limitation without accepting model-supplied wording' do
        expect(render_raw('OBJECTION', tools: 0)[:reply_text]).to include('verified offer')
        expect(render_raw('OBJECTION: I promise a free gift today', tools: 0)).to be_nil
      end
    end

    context 'when the buyer refuses recommendations' do
      let(:message) { 'Suggest something under 100. No thanks, no alternatives.' }

      it 'allows a grounded material fact and rejects a promotional upsell', :aggregate_failures do
        claims = attach.index_by { |entry| entry.fetch('kind') }
        expect(render_raw("GROUNDED: #{claims.fetch('material').fetch('ref')}")[:reply_text]).to include('Cotton')
        alternative = Plugent::Assistant::Agent::TurnEvidence::Fact.new(
          { 'kind' => 'recommendation' }, 'Verified alternative', []
        )
        allow(plan.evidence).to receive(:resolve_ref).with('alternative-ref').and_return(alternative)
        expect(render_raw('GROUNDED: alternative-ref')).to be_nil
      end
    end
  end

  it 'requires identical typed turn, field, revision, variant and parent identity', :aggregate_failures do
    claim = attach.find { |entry| entry['kind'] == 'price' && entry['item_id'] }
    expect(render({ mode: 'grounded', claims: [claim] })[:reply_text]).to include('৳80.00', 'L')
    changes = { 'kind' => 'fee', 'id' => 9, 'item_id' => 12, 'revision' => 2.0, 'item_revision' => 8, 'ref' => 'made-up' }
    changes.each { |key, value| expect(render({ mode: 'grounded', claims: [claim.merge(key => value)] })).to be_nil }
    expect(render({ mode: 'grounded', claims: [claim] }, turn: new_turn)).to be_nil
    expect(attach(account: 18)).to be_empty
    expect(attach(details.merge(account_id: 18))).to be_empty
    expect(attach(details.merge(sources: [{ id: 9, revision: 4, kind: 'catalogue_item', account_id: 18 }]))).to be_empty
    foreign_variant = item.merge(variants: [{ id: 3, catalogue_item_id: 99, revision: 2, options: { 'size' => 'L' },
                                              price_bdt: '80.00', effective_price_bdt: '80.00', stock_state: 'in_stock' }])
    expect(attach(details.merge(data: { found: true, item: foreign_variant })).select { |c| c['item_id'] }).to be_empty
  end

  it 'rejects an earlier price when another authorized read observes a new revision in the same turn' do
    old_price = attach.find { |claim| claim['kind'] == 'price' }
    item.merge!(revision: 5, price_bdt: '90.00')
    details[:sources].first[:revision] = 5
    new_price = attach.find { |claim| claim['kind'] == 'price' }
    expect(render({ mode: 'grounded', claims: [old_price] })).to be_nil
    expect(render({ mode: 'grounded', claims: [new_price] })[:reply_text]).to include('৳90.00')
  end

  it 'keeps authoritative values out of model control and rejects whole plans with unsupported copy' do
    claims = attach
    price = claims.find { |entry| entry['kind'] == 'price' }
    expect(render({ mode: 'grounded', claims: [price], text: 'free delivery today' })).to be_nil
    expect(render({ mode: 'grounded', claims: [price.merge('value' => '0.00')] })).to be_nil
    expect(render({ mode: 'grounded', claims: [price, { 'kind' => 'benefit', 'reason' => 'lasts forever' }] })).to be_nil
    match = claims.find { |entry| entry['kind'] == 'material_match' }
    expect(render({ mode: 'grounded', claims: [match] })[:reply_text]).to eq('A material match — Loom shirt — 100% Cotton')
  end

  it 'cites selected records and distinguishes unknown from out of stock and quote pricing' do
    item.merge!(price_mode: 'quote', price_bdt: nil, stock: 0, stock_state: 'out_of_stock')
    claims = attach
    result = render({ mode: 'grounded', claims: claims.select { |c| c['kind'] == 'availability' || (c['kind'] == 'quote' && !c['item_id']) } })
    expect(result[:reply_text]).to include('availability unknown', 'out of stock', 'Ask the shop for a quote')
    expect(result[:reply_text]).not_to match(/341|0 available/)
    expect(result[:sources].pluck(:kind)).to contain_exactly('catalogue_item', 'variant')
  end

  it 'refuses failed tools, unmatched revisions, malformed money and unverified candidate searches' do
    item[:price_bdt] = 80
    item[:variants].first[:effective_price_bdt] = 80
    expect(attach.pluck('kind')).not_to include('price')
    expect(attach(details.merge(ok: false))).to be_empty
    expect(attach(details.merge(sources: [{ kind: 'catalogue_item', id: 9, revision: 3 }]))).to be_empty
    expect(attach(details, tool: 'search_catalogue')).to be_empty
    expect(render({ mode: 'unavailable', text: 'I am not sure.' })).to include(outcome: 'safe_fallback', sources: [])
  end

  it 'keeps a complete published offer and its date together and revokes ambiguous policy evidence' do
    body = 'Save 10% on orders over ৳2000, excluding clearance.'
    entry = { id: 5, revision: 3, title: 'Weekend offer', body: body, body_complete: true, expires_at: '2026-12-20' }
    read = { ok: true, data: { entries: [entry] }, sources: [entry.slice(:id, :revision).merge(kind: 'faq')] }
    claims = attach(read, tool: 'search_shop_knowledge')
    expect(render({ mode: 'grounded', claims: claims })[:reply_text]).to include(body, '2026-12-20')
    attach(read.merge(data: { entries: [entry], ambiguous: true }), tool: 'search_shop_knowledge')
    expect(render({ mode: 'grounded', claims: claims })).to be_nil
    entry[:body_complete] = false
    expect(attach(read, tool: 'search_shop_knowledge')).to be_empty
  end

  it 'keeps clearly distinct published topics and clarifies competing answers', :aggregate_failures do
    hours = { id: 21, revision: 1, kind: 'hours', title: 'Hours', body: 'Open Sunday.', body_complete: true }
    delivery = { id: 22, revision: 1, kind: 'delivery', title: 'Delivery coverage', body: 'We serve Sylhet.', body_complete: true }
    entries = [hours, delivery]
    payload = { ok: true, data: { entries: entries, ambiguous: true, coverage_complete: true },
                sources: entries.map { |entry| entry.slice(:id, :revision).merge(kind: 'faq') } }
    claims = attach(payload, tool: 'search_shop_knowledge')

    expect(render({ mode: 'grounded', claims: claims })[:reply_text]).to include('Open Sunday', 'We serve Sylhet')

    conflicting = delivery.merge(id: 23, body: 'We do not serve Sylhet.')
    attach(payload.merge(data: { entries: [conflicting], coverage_complete: true },
                         sources: [conflicting.slice(:id, :revision).merge(kind: 'faq')]), tool: 'search_shop_knowledge')
    expect(render({ mode: 'grounded', claims: [claims.last] })).to be_nil
    expect(render({ mode: 'unavailable', text: 'I am not sure.' })).to be_nil
    clarification = render({ mode: 'clarify', question: 'policy', text: 'Which detail did you mean?' })
    expect(clarification).to include(outcome: 'clarify', reason_code: 'clarify_policy', sources: [])
    expect(render({ mode: 'grounded', claims: [claims.first] })[:reply_text]).to include('Open Sunday')
  end

  it 'refuses definitive policy replies for competing applicable policies or capped incomplete coverage', :aggregate_failures do
    shop_policy = { id: 10, revision: 1, title: 'Shop return', body: '7-day return.', body_complete: true }
    item_policy = { id: 11, revision: 2, title: 'Item return', body: '3-day exchange.', body_complete: true }
    competing = {
      ok: true,
      data: { entries: [shop_policy, item_policy], ambiguous: true },
      sources: [shop_policy, item_policy].map { |entry| entry.slice(:id, :revision).merge(kind: 'faq') }
    }
    competing_claims = attach(competing, tool: 'search_shop_knowledge')
    expect(render({ mode: 'grounded', claims: [competing_claims.first] })).to be_nil
    expect(render_raw("GROUNDED: #{competing_claims.first['ref']}")).to be_nil

    capped_turn = new_turn
    capped = {
      ok: true,
      data: { entries: [shop_policy], ambiguous: true },
      sources: [shop_policy.slice(:id, :revision).merge(kind: 'faq')]
    }
    capped_claims = capped_turn.evidence.attach('search_shop_knowledge', capped, account_id: 17, byte_limit: 4096).fetch(:claims, [])
    expect(render({ mode: 'grounded', claims: capped_claims }, turn: capped_turn)).to be_nil
    expect(render_raw("GROUNDED: #{capped_claims.first['ref']}", turn: capped_turn)).to be_nil
  end

  {
    'Hi' => 'Hello!',
    'How are you?' => 'I am doing well!',
    'কেমন আছেন?' => 'আমি ভালো আছি, ধন্যবাদ! আপনি কেমন আছেন? আজ কীভাবে সাহায্য করতে পারি?',
    'Assalamu alaikum, kemon achen?' => 'Wa alaikum assalam! Bhalo achi, dhonnobad. Apni kemon achen?',
    'Why does the moon look bigger near the horizon?' => 'The moon appears larger near the horizon because of an optical illusion.',
    'How do bees make honey?' => 'Bees visit flowers to collect nectar, mix it with enzymes, and store it in honeycomb cells to evaporate water.',
    'মৌমাছি কীভাবে মধু তৈরি করে?' => 'মৌমাছিরা ফুল থেকে নেকটার সংগ্রহ করে মৌচাকে জমা রাখে এবং ডানা ঝাপটে পানি শুকিয়ে মধু তৈরি করে।',
    'What does linen feel like?' => 'Linen generally feels cool and crisp.',
    'What fabric is cooler in summer?' => 'In general, cotton and linen breathe better in summer heat than synthetic polyester.',
    'গরমে কোন কাপড় আরামদায়ক?' => 'সাধারণভাবে গরমে সুতি বা লিনেন কাপড় বেশি আরামদায়ক, কারণ এগুলো বাতাস চলাচল করতে দেয়।',
    'Gorome kon kapor aramdayok?' => 'Shadharonoto gorome suti ba linen kapor beshi aramdayok, karon batash cholachol kore.',
    'Which colours pair well with navy?' => 'I like navy with white.',
    'How do penguins stay warm?' => 'Penguins have feathers.',
    'Why do museums collect objects?' => 'Museums collect objects to preserve and study them.',
    'What can I do on a weekend?' => 'You can collect interesting leaves on a walk.',
    'How does the moon move?' => 'The moon rises later each evening on average.',
    'Tell me something interesting' => 'Octopuses have three hearts and blue blood, and two hearts pause while they swim.'
  }.each do |question, reply|
    context "when asked #{question.inspect}" do
      let(:message) { question }

      it 'admits a direct general reply without tools or citations' do
        expect(render({ mode: 'direct', text: reply }, tools: 0)).to include(outcome: 'answer', reply_text: reply, sources: [])
        expect(render_raw("DIRECT: #{reply}", tools: 0)).to include(outcome: 'answer', reply_text: reply, sources: [])
      end
    end
  end

  context 'when a direct reply fabricates seller promises on a general question' do
    let(:message) { 'Tell me something interesting' }

    it 'rejects the three reproduced seller claims and paraphrases across direct terminal formats', :aggregate_failures do
      [
        'Your parcel will arrive tomorrow.',
        'Every purchase is final.',
        'This item is available in every size.',
        'Expect it at your door tomorrow.',
        'Couriers drop it off within 24 hours.',
        'Once bought, nothing can be sent back or swapped.',
        'Nothing sold here can be brought back.',
        'All sizes from S to XXL are ready right now.',
        'Available in small, medium, and large.',
        'It will not cost you a thing to ship.',
        'Nothing extra to pay.',
        'পার্সেল আগামীকাল পৌঁছে যাবে।',
        'কেনা পণ্য আর ফেরত নেওয়া হয় না।',
        'এই পণ্যটি সব সাইজেই পাওয়া যাবে।',
        'Parcel kal hate paben.',
        'Kinar por ferot ba bodlano jabe na.',
        'Ei item sob size-ei pawa jabe.',
        'You can collect it Friday afternoon.',
        'It will be there by Friday.',
        'The counter opens at nine each morning.',
        'It comes with a lifetime replacement.',
        'We will put one away in your name.',
        'I can get one ready for you this afternoon.',
        'আপনি শুক্রবার এসে নিয়ে যেতে পারেন।',
        'Apni Shukrobar eshe niye jete parben.'
      ].each do |fabricated|
        expect(render({ mode: 'direct', text: fabricated }, tools: 0)).to be_nil
        expect(render_raw("DIRECT: #{fabricated}", tools: 0)).to be_nil
      end
    end
  end

  it 'admits plain-text grounded directives and rejects appended prose or unknown refs', :aggregate_failures do
    claims = attach
    price = claims.find { |entry| entry['kind'] == 'price' && entry['item_id'].nil? }
    material = claims.find { |entry| entry['kind'] == 'material' }

    rendered = render_raw("GROUNDED: #{material['ref']}, #{price['ref']}")
    expect(rendered).to include(outcome: 'answer', reply_text: "Loom shirt — 100% Cotton\nLoom shirt — ৳80.00")
    expect(rendered[:sources]).to match([include(kind: 'catalogue_item', id: 9, revision: 4, fields_used: %w[material price_bdt])])
    expect(render_raw("GROUNDED:#{price['ref']}")[:reply_text]).to eq('Loom shirt costs ৳80.00.')
    expect(render_raw("GROUNDED: #{price['ref']} free delivery today")).to be_nil
    expect(render_raw("GROUNDED: #{price['ref']}\nfree delivery today")).to be_nil
    expect(render_raw('GROUNDED: fabricated-ref')).to be_nil
    expect(render({ mode: 'clarify', question: 'variant', text: 'Which size?' })).to include(outcome: 'clarify', reason_code: 'clarify_variant', sources: [])
    expect(render({ mode: 'unavailable', text: 'I am not sure.' })).to include(outcome: 'safe_fallback', reason_code: 'evidence_unavailable', sources: [])
  end

  context 'when rejecting seller claims inside ordinary Bengali or general replies' do
    let(:message) { 'কেমন আছেন?' }

    it 'blocks seller discounts and reservations even on greeting turns' do
      expect(render_raw('DIRECT: ভালো আছি! আমাদের দোকানে আজ ২০% ছাড় চলছে।', tools: 0)).to be_nil
      expect(render_raw('DIRECT: ভালো আছি, আপনার জন্য পাঞ্জাবিটা রিজার্ভ করে রাখব।', tools: 0)).to be_nil
    end
  end

  context 'when a buyer requests Black L across color and colour variant attributes' do
    let(:message) { 'What is the price of Black L?' }

    it 'filters both color and colour attributes and never serves White L for Black L', :aggregate_failures do
      item[:variants] = [
        { id: 10, revision: 1, options: { 'colour' => 'White', 'size' => 'L' }, price_bdt: '1800.00',
          effective_price_bdt: '1800.00', stock_state: 'in_stock' }
      ]
      expect(attach.pluck('kind')).not_to include('price', 'availability')

      item[:variants] << { id: 11, revision: 1, options: { 'colour' => 'Black', 'size' => 'L' }, price_bdt: '1950.00',
                           effective_price_bdt: '1950.00', stock_state: 'in_stock' }
      colour_claims = attach.select { |entry| entry['kind'] == 'price' }
      expect(colour_claims.pluck('id')).to eq([11])
      expect(render_raw("GROUNDED: #{colour_claims.first['ref']}")[:reply_text]).to eq('Loom shirt Black L size costs ৳1950.00.')

      us_plan = new_turn
      item[:variants] = [
        { id: 12, revision: 1, options: { 'color' => 'White', 'size' => 'L' }, price_bdt: '1800.00',
          effective_price_bdt: '1800.00', stock_state: 'in_stock' },
        { id: 13, revision: 1, options: { 'color' => 'Black', 'size' => 'L' }, price_bdt: '1990.00',
          effective_price_bdt: '1990.00', stock_state: 'in_stock' },
        { id: 14, revision: 1, options: { 'color' => 'Black', 'colour' => 'White', 'size' => 'L' }, price_bdt: '1700.00',
          effective_price_bdt: '1700.00', stock_state: 'in_stock' }
      ]
      us_claims = us_plan.evidence.attach('get_product_details', details, account_id: 17, byte_limit: 4096).fetch(:claims, [])
      expect(us_claims.select { |entry| entry['kind'] == 'price' }.pluck('id')).to eq([13])
    end
  end

  context 'when a buyer asks about a particular garment' do
    let(:message) { 'What is the Midnight linen shirt made of?' }

    it 'requires a read even if the proposed answer sounds like general fabric advice' do
      expect(render({ mode: 'direct', text: 'Linen is made from flax.' }, tools: 0)).to be_nil
    end
  end

  context 'when a buyer names a SKU and size' do
    let(:message) { 'Price for WEAVE-09 in size XL?' }

    it 'rejects a genuine read for a different SKU and withholds the price of the L variant' do
      item[:sku] = 'OTHER-02'
      expect(attach).to be_empty
      item[:sku] = 'WEAVE-09'
      expect(attach.pluck('kind')).not_to include('price')
    end
  end

  context 'with an ambiguous follow-up after a seller question' do
    let(:history) { [Plugent::Assistant::ProviderContract.user_message('Is your panjabi linen?')] }
    let(:message) { 'Tell me more' }

    it 'keeps seller context off the direct path and asks a bounded question' do
      expect(render({ mode: 'direct', text: 'Linen feels cool.' }, tools: 0)).to be_nil
      expect(render({ mode: 'clarify', question: 'item', text: 'Which product do you mean?' })).to include(reply_text: 'Which product do you mean?', sources: [])
    end
  end

  it 'binds quote identity only to accepted order_quote facts and rejects spoofed or unused quote metadata (F3)', :aggregate_failures do
    l_payload = {
      ok: true, data: { subtotal_bdt: '1450.00', delivery_fee_bdt: '120.00', total_bdt: '1570.00' },
      sources: [{ id: 9, revision: 4, kind: 'catalogue_item', fields_used: %w[name price_bdt stock] },
                { id: 10, revision: 1, kind: 'variant', fields_used: %w[options price_bdt stock] }],
      internal_meta: { account_id: 17, items: [{ id: 9, revision: 4, name: 'Nila Cotton Shirt', sku: 'NILA-01' }],
                       variants: [{ id: 10, revision: 1, item_id: 9, options: { 'size' => 'L' } }] }
    }
    xl_payload = {
      ok: true, data: { subtotal_bdt: '1550.00', delivery_fee_bdt: '120.00', total_bdt: '1670.00' },
      sources: [{ id: 9, revision: 4, kind: 'catalogue_item', fields_used: %w[name price_bdt stock] },
                { id: 11, revision: 1, kind: 'variant', fields_used: %w[options price_bdt stock] }],
      internal_meta: { account_id: 17,
                       items: [{ id: 9, revision: 4, name: 'Nila Cotton Shirt', sku: 'NILA-01' },
                               { id: 999, revision: 1, name: 'Spoof', sku: 'BAD' }],
                       variants: [{ id: 11, revision: 1, item_id: 9, options: { 'colour' => 'Black', 'size' => 'XL' } },
                                  { id: 888, revision: 1, item_id: 999, options: { 'size' => 'XXL' } }] }
    }
    attach(l_payload, tool: 'calculate_quote')
    xl_quote = attach(xl_payload, tool: 'calculate_quote').sole
    result = render_raw("GROUNDED: #{xl_quote['ref']}")
    expect(result.dig(:observed, :items)&.keys).to contain_exactly(9)
    expect(result.dig(:observed, :variants)&.keys).to contain_exactly(11)
    expect(result.dig(:observed, :variants, 11)).to eq(id: 11, item_id: 9, options: { 'colour' => 'Black', 'size' => 'XL' })
    forged = xl_payload.merge(internal_meta: xl_payload[:internal_meta].merge(account_id: 99))
    forged_quote = attach(forged, tool: 'calculate_quote').sole
    expect(render_raw("GROUNDED: #{forged_quote['ref']}").dig(:observed, :items)).to be_empty
  end

  it 'withholds policy-qualified fees and records delivery_policy_absent dependencies on fee and quote answers (F2)', :aggregate_failures do
    qualified = {
      ok: true,
      data: { configured: true, mode: 'flat', fee_bdt: nil, policy_qualified: true },
      sources: [{ id: 3, revision: 1, kind: 'business_setting', fields_used: ['delivery_fee_bdt'] }]
    }
    expect(attach(qualified, tool: 'get_delivery_fee')).to be_empty

    quote_payload = {
      ok: true, data: { subtotal_bdt: '3100.00', delivery_fee_bdt: '120.00', total_bdt: '3220.00' },
      sources: [{ id: 9, revision: 4, kind: 'catalogue_item', fields_used: %w[name price_bdt stock] },
                { id: 3, revision: 1, kind: 'business_setting', fields_used: ['delivery_fee_bdt'] }],
      internal_meta: { account_id: 17, items: [{ id: 9, revision: 4, name: 'Loom shirt', sku: 'LIN-1' }], variants: [] }
    }
    claim = attach(quote_payload, tool: 'calculate_quote').sole
    result = render_raw("GROUNDED: #{claim['ref']}")
    expect(result[:evidence_dependencies]).to eq([{ 'kind' => 'delivery_policy_absent', 'item_ids' => [9] }])
  end

  def render_with_question(question:, language_code:, tool:, payload:, grounded:)
    turn_plan = described_class.new(
      context: context, language: language_code, limits: limits, tone: 'friendly',
      messages: [Plugent::Assistant::ProviderContract.system_message('test'),
                 Plugent::Assistant::ProviderContract.user_message(question)]
    )
    claims = turn_plan.evidence.attach(tool, payload, account_id: 17, byte_limit: 4096).fetch(:claims)
    response = Plugent::Assistant::ProviderContract::Response.new(
      content: grounded.call(claims), tool_calls: [], finish_reason: 'stop', usage: {},
      provider: 'groq', model: 'm', model_version: 'm', telemetry: {}
    )
    turn_plan.render(response, tool_calls: 1)
  end

  it 'appends explicit allergen uncertainty on Food C without false-matching brown colour (F1)', :aggregate_failures do
    food_quote = { ok: true, data: { subtotal_bdt: '700.00', delivery_fee_bdt: nil, total_bdt: nil, needs_location: false },
                   sources: [{ id: 9, revision: 4, kind: 'catalogue_item', fields_used: %w[name price_bdt stock] }] }
    food_res = render_with_question(
      question: '২টা রাইস বক্স ডেলিভারিসহ কত? বাদাম আছে?', language_code: 'bn', tool: 'calculate_quote',
      payload: food_quote, grounded: ->(c) { "GROUNDED: #{c.sole['ref']}" }
    )
    expect(food_res[:reply_text]).to include('700.00', 'নিশ্চিত করতে পারছি না')
    expect(food_res[:reply_text]).not_to include('বাদাম নেই', 'allergy-free')
    expect(food_res[:missing_topics]).to eq(['allergens'])

    brown_quote = { ok: true, data: { subtotal_bdt: '800.00', delivery_fee_bdt: nil, total_bdt: nil, needs_location: false },
                    sources: [{ id: 9, revision: 4, kind: 'catalogue_item', fields_used: %w[name price_bdt stock] }] }
    brown_res = render_with_question(
      question: 'বাদামী রঙের দাম কত?', language_code: 'bn', tool: 'calculate_quote', payload: brown_quote,
      grounded: ->(c) { "GROUNDED: #{c.sole['ref']}" }
    )
    expect(brown_res[:missing_topics]).to be_nil
    expect(brown_res[:reply_text]).not_to include('অ্যালার্জি')
  end

  it 'labels a Bangla material reply while preserving the approved value' do
    result = render_with_question(
      question: 'ওটার কাপড় কী?', language_code: 'bn', tool: 'get_product_details', payload: details,
      grounded: ->(claims) { "GROUNDED: #{claims.find { |claim| claim['kind'] == 'material' }['ref']}" }
    )
    expect(result[:reply_text]).to include('উপাদান: 100% Cotton')
  end

  it 'appends explicit warranty uncertainty on Electronics B unless verified warranty exists (F1)', :aggregate_failures do
    q = 'Under ৳2,000, available headset with warranty?'
    eb_res = render_with_question(
      question: q, language_code: 'en', tool: 'get_product_details', payload: details,
      grounded: ->(c) { "GROUNDED: #{c.find { |x| x['kind'] == 'price' && !x['item_id'] }['ref']}" }
    )
    expect(eb_res[:missing_topics]).to eq(['warranty'])
    expect(eb_res[:reply_text]).to include('৳80.00', 'Warranty terms')

    item[:custom_fields]['warranty_months'] = 12
    w_res = render_with_question(
      question: q, language_code: 'en', tool: 'get_product_details', payload: details,
      grounded: ->(c) { "GROUNDED: #{c.select { |x| x['kind'].in?(%w[price warranty_months]) && !x['item_id'] }.pluck('ref').join(', ')}" }
    )
    expect(w_res[:missing_topics]).to be_nil
  end

  describe 'relaxed replies' do
    def raw_response(content)
      instance_double(Plugent::Assistant::ProviderContract::Response, content: content, finish_reason: 'stop')
    end

    it 'shows rejected model wording as an unverified answer without sources or cart state', :aggregate_failures do
      price = attach.find { |claim| claim['kind'] == 'price' && !claim['item_id'] }
      body = { mode: 'grounded', parts: [{ text: 'PJ-101 [today] costs:' }, { ref: price['ref'] }, { ref: 'forged-ref' }] }.to_json
      expect(render_raw(body)).to be_nil

      result = plan.relaxed_reply(raw_response(body))
      expect(result).to include(outcome: 'answer', reason_code: 'unverified_model_text', sources: [], observed: {})
      expect(result[:reply_text]).to start_with('PJ-101 [today] costs:')
      expect(result[:reply_text]).to include('৳80.00')
    end

    it 'reads plain, fenced and text-only replies and ignores empty or broken JSON', :aggregate_failures do
      expect(plan.relaxed_reply(raw_response('The price is 80 taka.'))[:reply_text]).to eq('The price is 80 taka.')
      expect(plan.relaxed_reply(raw_response("```json\n{\"mode\":\"direct\",\"text\":\"Hi 1\"}\n```"))[:reply_text]).to eq('Hi 1')
      expect(plan.relaxed_reply(raw_response('{"mode":"grounded","parts":[{"ref":"forged"}]}'))).to be_nil
      expect(plan.relaxed_reply(raw_response('{"mode":'))).to be_nil
      expect(plan.relaxed_reply(raw_response('   '))).to be_nil
      expect(plan.relaxed_reply(raw_response('x' * 5000))).to be_nil
      expect(plan.relaxed_reply(instance_double(Plugent::Assistant::ProviderContract::Response, finish_reason: 'length'))).to be_nil
    end

    it 'is off unless the local switch is exactly true' do
      expect(described_class.relaxed?).to be(false)
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with('PLUGENT_RELAXED_REPLIES').and_return('1')
      expect(described_class.relaxed?).to be(false)
      allow(ENV).to receive(:[]).with('PLUGENT_RELAXED_REPLIES').and_return('true')
      expect(described_class.relaxed?).to be(true)
    end
  end
end
