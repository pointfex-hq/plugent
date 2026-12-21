# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Agent::SessionContext do
  it 'S02-07 records the used answer order separately from an undisplayed search/clarification list' do
    records = { 11 => { id: 11, name: 'First read' }, 22 => { id: 22, name: 'Second read' } }
    compared = described_class.next_state(previous: {}, message: 'Compare these', observed: { items: records },
      result: { outcome: 'answer', sources: [{ kind: 'catalogue_item', id: 22 }, { kind: 'catalogue_item', id: 11 }] })
    expect(compared['displayed_items'].pluck('id')).to eq([22, 11])
    pending = described_class.next_state(previous: {}, message: 'Which gift?', observed: { candidates: records.values },
      result: { outcome: 'clarify', reason_code: 'clarify_item' })
    expect(pending['candidate_items'].pluck('id')).to eq([11, 22])
    expect(pending).not_to have_key('displayed_items')
  end

  it 'SALES-J04 remembers an accepted explicit new subject while an outage alone preserves the active cart' do
    prior = { 'selected_item' => { 'id' => 11, 'name' => 'Old gift', 'sku' => 'AB-1' },
              'cart' => [{ 'item_id' => 11, 'quantity' => 2 }], 'quantity' => 2, 'delivery_location' => 'sylhet' }
    uncertain = { outcome: 'safe_fallback', reason_code: 'evidence_unavailable', language: 'en' }
    next_state = described_class.next_state(previous: prior, message: 'Actually ZZ-404 price?', result: uncertain, observed: {})
    expect(next_state).to include('pending_subject' => { 'sku' => 'zz-404' }, 'delivery_location' => 'sylhet')
    expect(next_state.keys).not_to include('selected_item', 'cart', 'quantity')
    expect(Plugent::Assistant::Agent::PendingSubject.for_follow_up('Stock?', next_state)).to eq('zz-404')
    expect(Plugent::Assistant::Agent::PendingSubject.for_follow_up('What is the price of Cotton Gift Bag?', next_state)).to be_nil
    same = described_class.next_state(previous: prior, message: 'AB-1 warranty?', result: uncertain, observed: {})
    expect(same['selected_item']).to eq(prior['selected_item'])
    failed = described_class.next_state(previous: prior, message: 'Actually ZZ-404 price?',
      result: uncertain.merge(reason_code: 'provider_timeout'), observed: {})
    expect(failed['suspended_cart']).to eq(prior['cart'])
    expect(failed).not_to have_key('cart')
    expect(failed.dig('pending_subject', 'sku')).to eq('zz-404')
    unchanged = described_class.next_state(previous: prior, message: 'AB-1 price?',
      result: uncertain.merge(reason_code: 'provider_timeout'), observed: {})
    expect(unchanged['cart']).to eq(prior['cart'])
    expect(unchanged).not_to have_key('pending_subject')
  end

  it 'inherits language for bare SKUs and numbers while honoring explicit and script switches', :aggregate_failures do
    state = { 'language' => 'banglish' }
    expect(described_class.resolve_language('PNJ-104', nil, state)).to eq('banglish')
    expect(described_class.resolve_language('২', nil, state)).to eq('banglish')
    expect(described_class.resolve_language('English please', nil, state)).to eq('en')
    expect(described_class.resolve_language('ওটার কাপড় কী?', nil, state)).to eq('bn')
  end

  it 'remembers an accepted budget clarification and treats Bengali digits as a budget with unconfirmed scope' do
    pending = described_class.next_state(
      previous: {}, message: 'Show me a budget option',
      result: { outcome: 'clarify', reason_code: 'clarify_budget' }, observed: {}
    )

    expect(described_class.sanitize(pending)).to include('pending_clarification' => 'budget')
    accepted = described_class.next_state(
      previous: pending, message: '১৫০০', result: { outcome: 'clarify', reason_code: 'clarify_preference' }, observed: {}
    )
    expect(accepted).to include('budget' => { 'amount_bdt' => 1500, 'scope' => 'unconfirmed' })
    expect(described_class.prompt_section(accepted)).to include('BDT 1500', 'Scope is unconfirmed')
  end

  it 'does not turn an ambiguous number or rejected turn into an accepted budget' do
    pending = { 'pending_clarification' => 'budget' }
    ambiguous = described_class.next_state(
      previous: pending, message: '1500 or 1800', result: { outcome: 'clarify', reason_code: 'clarify_budget' }, observed: {}
    )
    rejected = described_class.next_state(previous: pending, message: '1500', result: { outcome: 'suppressed' }, observed: {})

    expect(ambiguous).not_to have_key('budget')
    expect(rejected).not_to have_key('budget')
  end

  it 'retains an explicit accepted quantity and clears it after an XL correction' do
    item = { id: 1, name: 'Loom' }
    l = { id: 8, item_id: 1, options: { size: 'L' } }
    xl = { id: 9, item_id: 1, options: { size: 'XL' } }
    accepted = described_class.next_state(
      previous: { selected_item: item, selected_variant: l }, message: '২টা',
      result: { outcome: 'answer' }, observed: {}
    )
    expect(accepted).to include('quantity' => 2)

    corrected = described_class.next_state(
      previous: accepted, message: 'na XL',
      result: { outcome: 'answer', sources: [{ id: 1, kind: 'catalogue_item' }, { id: 9, kind: 'variant' }] },
      observed: { items: { 1 => item }, variants: { 9 => xl } }
    )
    expect(corrected.dig('selected_variant', 'id')).to eq(9)
    expect(corrected).not_to have_key('quantity')
  end

  it 'replaces the delivery locality without retaining a fee or street address', :aggregate_failures do
    state = described_class.next_state(
      previous: { delivery_location: 'uttara', delivery_fee: 60 }, message: 'Actually deliver to Sylhet',
      result: { outcome: 'answer' }, observed: {}
    )
    expect(state).to include('delivery_location' => 'sylhet')
    expect(state).not_to have_key('delivery_fee')
    expect(described_class.prompt_section(state)).to include('sylhet', 'Look up the current fee')

    unknown = described_class.next_state(
      previous: state, message: 'Deliver to House 2, Bogura',
      result: { outcome: 'clarify', reason_code: 'clarify_location' }, observed: {}
    )
    expect(unknown).not_to have_key('delivery_location')
  end

  it 'clears both selected references when an accepted clarification has multiple candidates' do
    state = described_class.next_state(
      previous: { selected_item: { id: 1, name: 'Loom' }, selected_variant: { id: 8, item_id: 1, options: { size: 'L' } } },
      message: 'Which other shirt?', result: { outcome: 'clarify', reason_code: 'clarify_item' },
      observed: { candidates: [{ id: 2, name: 'Nila' }, { id: 3, name: 'Megh' }] }
    )

    expect(state).not_to have_key('selected_item')
    expect(state).not_to have_key('selected_variant')
  end

  it 'handles missing, nil, empty, invalid, single, and duplicate item clarification candidates safely (F8)', :aggregate_failures do
    prior = {
      'selected_item' => { 'id' => 1, 'name' => 'Loom' },
      'selected_variant' => { 'id' => 8, 'item_id' => 1, 'options' => { 'size' => 'L' } }
    }

    [
      {},
      { candidates: nil },
      { candidates: [] },
      { candidates: [{ id: 0, name: 'Bad' }, { id: 2, name: '' }, { id: 'bad', name: 'Str' }, 'bad'] }
    ].each do |observed|
      state = described_class.next_state(
        previous: prior, message: 'Dam koto?',
        result: { outcome: 'clarify', reason_code: 'clarify_item' }, observed: observed
      )
      expect(state).to include('pending_clarification' => 'item', 'selected_item' => prior['selected_item'])
      expect(state).not_to have_key('candidate_items')
    end

    single = described_class.next_state(
      previous: {}, message: 'Which?', result: { outcome: 'clarify', reason_code: 'clarify_item' },
      observed: { candidates: [{ id: 2, name: 'Nila' }] }
    )
    expect(single['candidate_items']).to eq([{ 'id' => 2, 'name' => 'Nila' }])

    dups = described_class.next_state(
      previous: prior, message: 'Which?', result: { outcome: 'clarify', reason_code: 'clarify_item' },
      observed: { candidates: [{ id: 2, name: 'Nila' }, { id: 2, name: 'Nila' }] }
    )
    expect(dups['candidate_items']).to eq([{ 'id' => 2, 'name' => 'Nila' }])
    expect(dups['selected_item']).to eq(prior['selected_item'])

    variant_clarify = described_class.next_state(
      previous: prior, message: 'Which size?', result: { outcome: 'clarify', reason_code: 'clarify_variant' }, observed: {}
    )
    expect(variant_clarify).to include('pending_clarification' => 'variant', 'selected_item' => prior['selected_item'])
    expect(variant_clarify).not_to have_key('selected_variant')

    resolved = described_class.next_state(
      previous: single, message: 'Nila please',
      result: { outcome: 'answer', sources: [{ id: 2, kind: 'catalogue_item' }] },
      observed: { items: { 2 => { id: 2, name: 'Nila' } } }
    )
    expect(resolved).not_to have_key('pending_clarification')
    expect(resolved).not_to have_key('candidate_items')
    expect(resolved.dig('selected_item', 'id')).to eq(2)
  end

  it 'clears stale item or variant selection on multi-item or multi-variant results (F3)', :aggregate_failures do
    prior = {
      'selected_item' => { 'id' => 1, 'name' => 'Loom' },
      'selected_variant' => { 'id' => 8, 'item_id' => 1, 'options' => { 'size' => 'L' } },
      'quantity' => 2
    }
    multi_item = described_class.next_state(
      previous: prior, message: 'Quote for both Loom and Nila',
      result: { outcome: 'answer', sources: [{ id: 1, kind: 'catalogue_item' }, { id: 2, kind: 'catalogue_item' }] },
      observed: { items: { 1 => { id: 1, name: 'Loom' }, 2 => { id: 2, name: 'Nila' } } }
    )
    expect(multi_item).not_to have_key('selected_item')
    expect(multi_item).not_to have_key('selected_variant')
    expect(multi_item).not_to have_key('quantity')

    multi_variant = described_class.next_state(
      previous: prior, message: 'L and XL price?',
      result: { outcome: 'answer', sources: [{ id: 1, kind: 'catalogue_item' }, { id: 8, kind: 'variant' }, { id: 9, kind: 'variant' }] },
      observed: { items: { 1 => { id: 1, name: 'Loom' } },
                  variants: { 8 => { id: 8, item_id: 1, options: { 'size' => 'L' } },
                              9 => { id: 9, item_id: 1, options: { 'size' => 'XL' } } } }
    )
    expect(multi_variant.dig('selected_item', 'id')).to eq(1)
    expect(multi_variant).not_to have_key('selected_variant')
    expect(multi_variant).not_to have_key('quantity')
  end
end
