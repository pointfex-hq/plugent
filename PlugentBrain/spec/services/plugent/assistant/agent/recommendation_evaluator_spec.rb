# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::RecommendationEvaluator do
  let(:context) { instance_double(Plugent::AssistantContext, account_id: 17) }
  let(:limits) { Plugent::Assistant::Agent::Limits.from_env }

  def build_turn(message, language: 'en', session_state: nil)
    messages = [
      Plugent::Assistant::ProviderContract.system_message('test'),
      Plugent::Assistant::ProviderContract.user_message(message)
    ]
    Plugent::Assistant::Agent::TerminalPlan.new(
      context: context, language: language, messages: messages, limits: limits, session_state: session_state
    )
  end

  def details_for(item)
    { ok: true, data: { found: true, item: item }, sources: [{ id: item[:id], revision: item[:revision], kind: 'catalogue_item' }] }
  end

  def render_raw(turn, content, tools: 1)
    response = instance_double(Plugent::Assistant::ProviderContract::Response, content: content, finish_reason: 'stop')
    turn.render(response, tool_calls: tools)
  end

  it 'recommends only the verified in-budget available candidate across a three-product fixture', :aggregate_failures do
    turn = build_turn('Recommend something better within ৳2000 budget', language: 'en')
    in_budget = { id: 1, revision: 1, name: 'Cotton Panjabi', price_mode: 'fixed', price_bdt: '1800.00',
                  stock_state: 'in_stock', custom_fields: { 'material' => '100% Cotton' }, variants: [] }
    over_budget = { id: 2, revision: 1, name: 'Silk Panjabi', price_mode: 'fixed', price_bdt: '2900.00',
                    stock_state: 'in_stock', custom_fields: { 'material' => 'Pure Silk' }, variants: [] }
    unknown_stock = { id: 3, revision: 1, name: 'Linen Panjabi', price_mode: 'fixed', price_bdt: '1600.00',
                      stock_state: 'unknown', custom_fields: { 'material' => 'Linen' }, variants: [] }
    quote_item = { id: 4, revision: 1, name: 'Custom Panjabi', price_mode: 'quote', price_bdt: nil,
                   stock_state: 'in_stock', custom_fields: {}, variants: [] }

    c1 = turn.evidence.attach('get_product_details', details_for(in_budget), account_id: 17, byte_limit: 4096).fetch(:claims, [])
    c2 = turn.evidence.attach('get_product_details', details_for(over_budget), account_id: 17, byte_limit: 4096).fetch(:claims, [])
    c3 = turn.evidence.attach('get_product_details', details_for(unknown_stock), account_id: 17, byte_limit: 4096).fetch(:claims, [])
    c4 = turn.evidence.attach('get_product_details', details_for(quote_item), account_id: 17, byte_limit: 4096).fetch(:claims, [])

    rec = c1.find { |claim| claim['kind'] == 'recommendation' }
    expect(rec).not_to be_nil
    expect(c2.pluck('kind')).not_to include('recommendation')
    expect(c3.pluck('kind')).not_to include('recommendation')
    expect(c4.pluck('kind')).not_to include('recommendation')

    rendered = render_raw(turn, "GROUNDED: #{rec['ref']}")
    expect(rendered[:reply_text]).to include('Cotton Panjabi', '৳1800.00', 'within your ৳2000 budget', 'available', '100% Cotton')
    expect(rendered[:sources].pluck(:id)).to eq([1])
  end

  it 'compares recorded differences and states when the price-difference reason is unavailable', :aggregate_failures do
    turn = build_turn('Why is it more expensive?', language: 'en')
    cotton = { id: 1, revision: 1, name: 'Cotton Panjabi', price_mode: 'fixed', price_bdt: '1800.00',
               stock_state: 'in_stock', custom_fields: { 'material' => '100% Cotton' }, variants: [] }
    silk = { id: 2, revision: 1, name: 'Silk Panjabi', price_mode: 'fixed', price_bdt: '2900.00',
             stock_state: 'unknown', custom_fields: { 'material' => 'Pure Silk' }, variants: [] }

    turn.evidence.attach('get_product_details', details_for(cotton), account_id: 17, byte_limit: 4096)
    claims = turn.evidence.attach('get_product_details', details_for(silk), account_id: 17, byte_limit: 4096).fetch(:claims, [])
    comparison = claims.find { |claim| claim['kind'] == 'price_comparison' }

    rendered = render_raw(turn, "GROUNDED: #{comparison['ref']}")
    expect(rendered[:reply_text]).to include('Cotton Panjabi — ৳1800.00 — available — 100% Cotton')
    expect(rendered[:reply_text]).to include('Silk Panjabi — ৳2900.00 — availability unknown — Pure Silk')
    expect(rendered[:reply_text]).to include("seller's specific reason for the price difference is not listed")
    expect(render_raw(turn, "GROUNDED: #{comparison['ref']} because handloom takes longer")).to be_nil
  end

  it 'asks one focused clarification for underspecified gifts and parses mixed-script SKU and informal spelling', :aggregate_failures do
    gift_turn = build_turn('Suggest something for my sister', language: 'en')
    expect(render_raw(gift_turn, 'CLARIFY: preference', tools: 0)).to include(
      outcome: 'clarify', reason_code: 'clarify_preference',
      reply_text: 'What style, colour, size, or budget would you prefer?', sources: []
    )

    mixed_turn = build_turn('PNJ-204-এর blak L er dam?', language: 'mixed')
    item = {
      id: 20, revision: 1, name: 'Festive Panjabi / উৎসব পাঞ্জাবি', sku: 'PNJ-204',
      price_mode: 'fixed', price_bdt: '1750.00', stock_state: 'in_stock', custom_fields: {},
      variants: [
        { id: 30, revision: 1, options: { 'colour' => 'White', 'size' => 'L' }, price_bdt: '1800.00',
          effective_price_bdt: '1800.00', stock_state: 'in_stock' },
        { id: 31, revision: 1, options: { 'colour' => 'Black', 'size' => 'L' }, price_bdt: '1950.00',
          effective_price_bdt: '1950.00', stock_state: 'in_stock' }
      ]
    }
    claims = mixed_turn.evidence.attach('get_product_details', details_for(item), account_id: 17, byte_limit: 4096).fetch(:claims, [])
    price_claims = claims.select { |c| c['kind'] == 'price' }
    expect(price_claims.pluck('id')).to eq([31])
  end

  it 'preserves terse Banglish language continuity and honors explicit Bengali and English switches', :aggregate_failures do
    expect(Plugent::Assistant::Agent::SessionContext.resolve_language('dam?', nil, { 'language' => 'banglish' })).to eq('banglish')
    expect(Plugent::Assistant::Agent::SessionContext.resolve_language('black ta?', nil, { 'language' => 'banglish' })).to eq('banglish')
    expect(Plugent::Assistant::Agent::SessionContext.resolve_language('Reply in English please', nil, { 'language' => 'bn' })).to eq('en')
    expect(Plugent::Assistant::Agent::SessionContext.resolve_language('বাংলায় বলুন', nil, { 'language' => 'en' })).to eq('bn')
  end

  it 'enforces the same hard budget for plain, comma-formatted, and Bengali-digit limits', :aggregate_failures do
    over_item = { id: 40, revision: 1, name: 'Classic Panjabi', price_mode: 'fixed', price_bdt: '1800.00',
                  stock_state: 'in_stock', custom_fields: { 'material' => 'Cotton' }, variants: [] }
    fit_item = { id: 41, revision: 1, name: 'Budget Panjabi', price_mode: 'fixed', price_bdt: '1400.00',
                 stock_state: 'in_stock', custom_fields: { 'material' => 'Cotton' }, variants: [] }

    ['Recommend a panjabi under 1500', 'Recommend a panjabi under 1,500', 'Recommend a panjabi under ১,৫০০',
     '১,৫০০ টাকার মধ্যে ভালো পাঞ্জাবি সাজেস্ট করুন', '1,500 er moddhe panjabi suggest korun'].each do |prompt|
      evaluator = described_class.new(prompt, language: 'en')
      expect(evaluator.budget_bdt).to eq(BigDecimal(1500))

      turn = build_turn(prompt, language: 'en')
      over_claims = turn.evidence.attach('get_product_details', details_for(over_item), account_id: 17, byte_limit: 4096).fetch(:claims, [])
      fit_claims = turn.evidence.attach('get_product_details', details_for(fit_item), account_id: 17, byte_limit: 4096).fetch(:claims, [])

      expect(over_claims.pluck('kind')).not_to include('recommendation')
      rec = fit_claims.find { |claim| claim['kind'] == 'recommendation' }
      expect(rec).not_to be_nil
      expect(render_raw(turn, "GROUNDED: #{rec['ref']}")[:reply_text]).to include('Budget Panjabi', '৳1400.00', 'within your ৳1500 budget')
    end
  end
end
