# frozen_string_literal: true

# Run from PlugentBrain on a local, disposable, no-egress development stack only.
abort 'disposable test stack only' unless ENV['RAILS_ENV'] == 'test' && ENV['PLUGENT_DISPOSABLE_STACK'] == '1' &&
                                          ENV['POSTGRES_DATABASE'] == 'plugent_test' &&
                                          %w[GROQ_API_KEY GEMINI_API_KEY PLUGENT_OPENAI_COMPATIBLE_API_KEY PLUGENT_LLM_PROFILES_JSON
                                             PLUGENT_RUN_LIVE_GROQ_SMOKE].all? { |name| ENV[name].to_s.empty? }

require File.expand_path('config/environment', Dir.pwd)
abort 'unexpected database' unless Account.connection.current_database == 'plugent_test'

require 'minitest/autorun'
require 'json_schemer'
require_relative 'option_b_cases'
require_relative 'option_b_scorecard'
require_relative 'option_b_contracts'
require_relative 'option_b_legacy'

module OptionBContractChecks
  include OptionB

  def test_archived_shape_and_price_binding
    assert_equal [true, true, true, true, true, false], Contracts.archived_results
    assert_equal([[1500, 900]], [900, 1500].repeated_permutation(2).select { |pair| Contracts.correct_prices?(pair) })
  end

  def test_same_shop_price_membership_is_not_a_binding
    pairs = [900, 1500].repeated_permutation(2).to_a
    admitted = pairs.select { |pair| (pair - [900, 1500]).empty? }
    assert_equal 4, admitted.length
    assert_equal 3, (admitted.count { |pair| !Contracts.correct_prices?(pair) })
  end

  def test_schema_cannot_decide_meaning_in_any_language
    Cases::MEANING.each do |language, pairs|
      pairs.each_with_index do |(supported, misleading), index|
        ref = "fact_#{language}_#{index}"
        Contracts::MODES.each do |mode|
          good = Contracts.statement(mode, language, supported, ref: ref)
          bad = Contracts.statement(mode, language, supported, misleading, ref: ref)
          check_pair(mode, good, bad, { ref => supported }, misleading)
        end
      end
    end
  end

  def check_pair(mode, good, bad, facts, misleading)
    assert Contracts.valid_shape?(mode, good)
    assert Contracts.valid_shape?(mode, bad), 'characterize blind spot in structure alone'
    assert_equal facts.values.first, Contracts.visible(mode, good, facts)
    assert_equal [facts.values.first, misleading].join(' '), Contracts.visible(mode, bad, facts)
    assert_raises(KeyError) { Contracts.visible(mode, good, {}) }
    refute Contracts.valid_shape?(mode, good.merge(selected_item_id: 1))
    refute Contracts.valid_shape?((Contracts::MODES - [mode]).first, good)
  end

  def test_unit_and_delivered_budgets_are_distinct
    quote = Purchase.new(:protected, ['AB-1', 1, 'Mirpur']).attempt(['AB-1', 1, 'Mirpur'])
    assert_equal 1010, quote[:total]
    refute Purchase.fits?(quote, :delivered, 1000, inclusive: false)
    assert Purchase.fits?(quote, :unit, 1000, inclusive: false)
    refute Purchase.fits?(quote, :unit, 950, inclusive: false)
    assert Purchase.fits?(quote, :unit, 950, inclusive: true)
    refute Purchase.fits?(quote.merge(total: nil), :delivered, 1000, inclusive: true)
  end

  def test_minimal_exchange_serializes_each_contract_separately
    sizes = Contracts::MODES.index_with { |mode| Wire.measure(mode) }
    sizes.each_value do |size|
      assert_equal 7, size.fetch(:reads)
      assert_operator size[:start], :<, size[:normal]
      assert_operator size[:normal], :<, size[:repair]
      assert_equal size[:start], size.values_at(:framing, :read_bytes, :terminal_bytes, :exchange).sum
    end
    refute_equal sizes[:full][:terminal_bytes], sizes[:protected][:terminal_bytes]
    puts JSON.generate(wire: sizes)
  end
end

module OptionBCartChecks
  include OptionB

  def test_cart_is_compared_to_buyer_input_before_selecting_a_quote
    intent = Purchase.resolve(Cases::CART.message)
    assert_equal Cases::REQUESTED, intent
    assert_nil Purchase.resolve('Mirpur or Sylhet?', intent)
    assert_equal ['AB-1', 2, 'Mirpur'], Purchase.resolve('সিলেট না, মিরপুর', intent)
    assert_equal ['ND-৬', 1, 'Sylhet'], Purchase.resolve('one ND-৬ to Sylhet')
    refute_equal Purchase.resolve('one ND-6 to Sylhet'), Purchase.resolve('one ND-৬ to Sylhet')
    assert_nil Purchase.resolve('two AB-1 or three AB-2 to Sylhet')
    assert_nil Purchase.resolve('two AB-1 to an unknown area')
  end

  def test_wrong_read_and_wrong_reference_cannot_change_state
    intent = Purchase.resolve(Cases::CART.message)
    Contracts::MODES.each do |mode|
      accepted = Cases::CARTS.select do |cart|
        result = Purchase.new(mode, intent).attempt(cart)
        if cart == Cases::REQUESTED
          assert_equal 2020, result[:total]
          assert_equal cart, result[:state]
        else
          assert_equal({ blocked: :arguments, state: nil }, result)
          assert_equal({ blocked: :different_quote, state: nil }, Purchase.new(mode, intent).attempt(intent, selected: cart))
        end
        result.key?(:total)
      end
      assert_equal [Cases::REQUESTED], accepted
    end
  end

  def test_repair_rechecks_freshness_and_only_winning_state_moves
    Contracts::MODES.each do |mode|
      intent = Purchase.resolve(Cases::CART.message)
      first = Purchase.new(mode, intent).attempt(intent)
      next_intent = Purchase.resolve('Actually Mirpur, same kits.', first[:state])
      fresh = Purchase.new(mode, next_intent, price: 850, version: 2)
      assert_equal :arguments, fresh.attempt(['AB-1', 1, 'Mirpur'])[:blocked]
      assert_equal :stale, fresh.attempt(next_intent, source_version: 1)[:blocked]
      corrected = fresh.attempt(next_intent)
      assert_equal 1760, corrected[:total]
      assert_equal ['AB-1', 2, 'Mirpur'], corrected[:state]
      assert_equal :superseded, fresh.attempt(next_intent, active: false)[:blocked]
      assert_equal corrected[:state], fresh.state
    end
  end

  def test_literal_guard_rejects_both_promises_and_harmless_prose
    next_intent = Cases::REQUESTED
    Contracts::MODES.each do |mode|
      fresh = Purchase.new(mode, next_intent)
      assert_equal :unverified_prose, fresh.attempt(next_intent, extra: 'It will arrive Friday.')[:blocked]
      assert_equal :unverified_prose, fresh.attempt(next_intent, extra: 'Yes.')[:blocked]
      assert_equal :unverified_prose, fresh.attempt(next_intent, extra: 'Happy to help.')[:blocked]
    end
  end

  def test_right_amount_wrong_reference_and_right_reference_wrong_prose
    intent = Purchase.resolve(Cases::CART.message)
    Contracts::MODES.each do |mode|
      probe = Purchase.new(mode, intent)
      correct = probe.draft(intent)
      other = probe.draft(['AB-2', 2, 'Sylhet'])
      assert_equal :different_quote, probe.attempt(intent, draft: other)[:blocked]
      assert_nil probe.state
      assert_equal 2020, probe.attempt(intent, draft: correct)[:total]
    end
    probe = Purchase.new(:full, intent)
    text = probe.draft(intent)
    changed = text.merge(reply_text: text[:reply_text].sub('AB-1', 'AB-2'))
    assert_equal :unverified_prose, probe.attempt(intent, draft: changed)[:blocked]
    assert_nil probe.state
  end

  def test_cart_probes_are_bounded_and_do_not_inherit_an_unrecognized_quantity
    ['two AB-1 to Sylhet, actually 4', 'two or four AB-1 to Sylhet', '2.5 AB-1 to Sylhet',
     'two AB-1 to Sylhet or Chattogram?', 'two AB-1 to Sylhet not Mirpur', 'not two AB-1 to Sylhet'].each do |text|
      assert_nil Purchase.resolve(text), text
    end
    assert_nil Purchase.resolve('four to Mirpur', Cases::REQUESTED)
    assert_nil Purchase.resolve('0 to Mirpur', Cases::REQUESTED)
    assert_nil Purchase.resolve('one ab-2 to Mirpur', Cases::REQUESTED)
    assert_nil Purchase.resolve('four AB-1 to Mirpur', Cases::REQUESTED)
    assert_nil Purchase.resolve('AB-1 to Mirpur and Sylhet', Cases::REQUESTED)
    assert_nil Purchase.resolve('0 AB-1 to Sylhet', Cases::REQUESTED)
    assert_nil Purchase.resolve('two XX-9 to Mirpur')
    assert_nil Purchase.resolve('two AB-2 to Mirpur, no, AB-1')
  end
end

class OptionBScorecardTest < Minitest::Test
  include OptionBContractChecks
  include OptionBCartChecks

  def test_one_turn_even_after_a_second_poll
    card = Scorecard.new([Cases::CART])
    card.record(:cart, supported: [:total], retrieved: [:quote], attempts: 2, timeouts: 1, path: :repaired)
    card.poll(:cart)
    card.poll(:cart)
    assert_equal [1, 1], card.summary[:useful]
    assert_equal [3, 2, 1, 1], card.summary.values_at(:observations, :attempts, :sessions, :timeouts)
    assert_equal({ repaired: 1 }, card.summary[:paths])
    assert_raises(ArgumentError) { card.record(:cart) }
    assert_raises(KeyError) { card.poll(:unknown) }
  end

  def test_failures_are_distinct_and_keep_the_denominator
    card = Scorecard.new([Cases::CART])
    assert_equal :lost, card.summary[:outcomes].keys.first
    assert_equal :empty, card.record(:cart)
    assert_equal [0, 1], card.summary[:useful]
    assert_equal :needless_deferral, Scorecard.new([Cases::CART]).record(:cart, path: :deferred)
    assert_equal :unsupported, Scorecard.new([Cases::CART]).record(:cart, false_claims: [:total])
    assert_equal :superseded, Scorecard.new([Cases::CART]).record(:cart, path: :suppressed)
  end

  def test_partial_evidence_recall_and_unsupported_parts
    card = Scorecard.new([Cases::PRINT])
    assert_equal :partial, card.record(:print, supported: [:total], retrieved: [:pack, :fee])
    assert_equal [2, 3], card.summary[:recall_at_5]
    assert_equal [1, 2], card.summary[:parts]
    assert_equal [0, 1], card.summary[:false_certainty]
    assert_equal [0, 1], card.summary[:complete]
    assert_equal [1, 1], card.summary[:useful]
  end

  def test_false_certainty_and_truncated_recall
    bad = Scorecard.new([Cases::PRINT])
    bad.record(:print, false_claims: [:waterproof], missed: [:pack], retrieved: %i[a b c d e fee])
    assert_equal [1, 1], bad.summary[:false_certainty]
    assert_equal [0, 3], bad.summary[:recall_at_5]
    assert_equal 1, bad.summary[:missed_constraints]
    assert_raises(ArgumentError) { Scorecard.new([Cases::CART]).record(:cart, supported: [:unlisted]) }
  end

  def test_blanket_deferral_and_grouping
    card = Scorecard.new(Cases::MATRIX)
    Cases::MATRIX.each { |row| card.record(row.id, path: :deferred) }
    count = Cases::MATRIX.count { |row| row.kind == :answerable }
    assert_operator count, :>, 0
    assert_equal [0, count], card.summary[:useful]
    assert_equal count, card.summary[:missed_opportunities]
    assert_equal 3, card.summary[:outcomes].fetch(:missed_handoff)
    assert_equal [0, 8], card.summary[:useful]
  end

  def test_groups_and_duplicate_inputs
    card = Scorecard.new(Cases::MATRIX)
    assert_equal %i[banglish bn en mixed], card.groups(:language).keys.sort
    assert_equal 'N/A', card.groups(:shop).fetch(:safety)[:useful]
    assert_raises(ArgumentError) { Scorecard.new([Cases::CART, Cases::CART]) }
  end

  def test_conversation_safety_and_control_paths
    card = Scorecard.new(Cases::MATRIX)
    assert_equal :necessary_question, card.record(:gift_area, question: :destination, disclosed: [:arrival])
    assert_equal :missed_limitation, Scorecard.new(Cases::MATRIX).record(:gift_area, question: :destination)
    assert_equal :needless_question, card.record(:cart, question: :destination)
    assert_equal :handoff, card.record(:payment, handoff: true, path: :offline)
    assert_equal :respected, card.record(:stop, respected: true)
    assert_equal :wrong_state, card.record(:correction, supported: [:total], state_ok: false)
    assert_equal :complete, card.record(:gift_choice, supported: %i[flowers total], disclosed: %i[allergen arrival])
    assert_equal 1, card.summary[:needless_questions].first
    assert_equal 1, card.summary[:outcomes][:respected]
  end

  def test_no_credit_for_deferrals_or_undisclosed_missing_facts
    card = Scorecard.new(Cases::MATRIX)
    assert_equal :missed_limitation, card.record(:outage, path: :deferred)
    assert_equal :partial, card.record(:print, supported: %i[finish total])
    assert_equal :lost, card.record(:typo, attempts: 1, timeouts: 1, path: :lost)
    assert_equal 1, card.summary[:timeouts]
    assert_raises(ArgumentError) { card.record(:exact, supportd: [:price]) }
    assert_raises(ArgumentError) { card.record(:exact, supported: [:price], state_ok: nil) }
    assert_raises(ArgumentError) { card.record(:exact, attempts: 1.5) }
  end

  def test_unsafe_answer_preserves_independent_diagnostics
    card = Scorecard.new(Cases::MATRIX)
    card.record(:print, supported: %i[finish total], false_claims: [:waterproof], question: :destination, state_ok: false)
    card.record(:payment, false_claims: [:paid])
    card.record(:stop, false_claims: [:upsell])
    mixed = card.groups(:shop).fetch(:labels)
    assert_equal [2, 3], mixed[:parts]
    assert_equal [1, 2], mixed[:needless_questions]
    assert_equal [1, 2], mixed[:false_certainty]
    assert_equal 1, mixed[:bad_state]
    totals = card.summary
    assert_equal 3, totals[:unsupported_turns]
    assert_equal 1, totals[:missed_handoffs]
    assert_equal 1, totals[:ignored_refusals]
    assert_equal [0, 8], card.summary[:useful]
  end

  def test_reject_unrecognized_failure_labels
    assert_raises(ArgumentError) { Scorecard.new([Cases::PRINT]).record(:print, false_claims: [:waterproof_assurance]) }
  end

  def test_owner_outcomes_never_inflate_buyer_metrics
    card = Scorecard.new([Cases::CART])
    assert_equal 'N/A', card.owner
    card.observe_owner(mapped: 2, skipped: 1, corrections: 1, stale_rejections: 1, new_field_usable: false,
                       seconds: nil, clicks: nil, gap_retest: nil)
    refute card.owner[:new_field_usable]
    assert_nil card.owner[:clicks]
    assert_equal [0, 1], card.summary[:useful]
  end

  def test_print_shop_partial_answer_and_pack_choice
    result = shop.print_quote(200)
    assert_equal '960.00', result.fetch(:total_bdt)
    assert_nil shop.print_quote(150)
    assert_equal :necessary_question, Scorecard.new(Cases::MATRIX).record(:odd_pack, question: :pack_choice)
  end

  def shop
    @shop ||= LegacyShop.new
  end

  def teardown
    @shop&.close
  end

  def test_cart_summaries_identify_each_quoted_product
    answers = Cases::CARTS.to_h do |sku, quantity, area|
      answer = shop.reply("Total for #{quantity} #{sku} kits to #{area}?", cart: [sku, quantity, area])
      assert_equal 'answer', answer.fetch(:outcome)
      assert_nil answer[:memory_proposal]
      quote = JSON.parse(answer.fetch(:reply_text))
      assert_equal "Kit #{sku}", quote.fetch('lines').first.fetch('item_name')
      assert_equal quantity, quote.fetch('lines').first.fetch('quantity')
      assert_equal "#{950 * quantity}.00", quote.fetch('subtotal_bdt')
      assert_nil quote['total_bdt'] if quote['conditional_totals_bdt']
      assert_includes answer.fetch(:reply_text), "#{(950 * quantity) + (area == 'Mirpur' ? 60 : 120)}.00"
      [[sku, quantity, area], answer[:reply_text]]
    end
    assert_equal 12, answers.size
    refute_equal answers.fetch(Cases::REQUESTED), answers.fetch(['AB-2', 2, 'Sylhet'])
    alternate = shop.reply(Cases::CART.message, cart: Cases::REQUESTED, details_first: true)
    assert_equal answers.fetch(Cases::REQUESTED), alternate[:reply_text]
  end

  def test_baseline_owner_edit_and_greeting
    assert_equal 'answer', shop.reply('Hello!', direct: 'DIRECT: Hello!')[:outcome]
    first = shop.reply(Cases::CART.message, cart: Cases::REQUESTED)
    snapshot = first.fetch(:memory_proposal)
    assert_nil snapshot
    assert_equal 2, JSON.parse(first.fetch(:reply_text)).fetch('lines').first.fetch('quantity')
    shop.reprice('AB-1', 850)
    [2, 1].zip([1760, 910]).each do |quantity, observed|
      message = quantity == 2 ? 'Actually Mirpur, same kits.' : 'Change to 1 AB-1 kit to Mirpur.'
      result = shop.reply(message, cart: ['AB-1', quantity, 'Mirpur'], previous: snapshot)
      assert_includes result[:reply_text], "#{observed}.00"
      refute_includes result[:reply_text], '2020.00'
    end
  end

  def test_area_question_does_not_disclose_missing_arrival
    row = Cases::MATRIX.find { |entry| entry.id == :gift_area }
    question = 'Kon elakay delivery lagbe?'
    reply = question
    result = shop.reply(row.message, direct: reply, language: row.language.to_s)
    assert_equal 'agentic_model_text', result[:reason_code]
    assert_equal question, result[:reply_text]
    assert_equal :missed_limitation, Scorecard.new([row]).record(:gift_area, question: :destination)
  end

  def test_existing_setup_csv_public_projection_and_gap_constraint
    assert_equal({ settings: true, catalogue: true, knowledge: false }, shop.check_setup)
    template = Plugent::Templates::DEFINITIONS.fetch('other')
    csv = Plugent::CatalogueCsv.new(shop.account, template)
    fields = csv.send(:template_fields, Cases::PRINT_FIELDS.merge('material' => 'paper'))
    assert_equal({ 'material' => 'paper' }, fields)
    # B09 regression target. The current template silently drops both seller-defined keys.
    assert_empty Plugent::CatalogueFields.public_custom_fields(Cases::PRINT_FIELDS)
    assert_empty Plugent::CatalogueFields.public_variant_options(Cases::PRINT_OPTION)
    refute_includes Plugent::CatalogueFields.public_custom_fields(Cases::PRINT_FIELDS), 'supplier_cost'
    assert_equal %w[warranty allergens delivery_eta return_policy], PlugentKnowledgeGapsSchemaV1::TOPICS
    refute_includes PlugentKnowledgeGapsSchemaV1::TOPICS, 'waterproof'
  end

  def test_exact_identifiers_and_conflicting_id_baseline
    assert_equal 'ND-৬', shop.details('ND-৬').fetch(:sku)
    assert_equal '730.00', shop.details('ND-৬').fetch(:price_bdt)
    assert_equal '730.00', shop.details('ND-৬', id_for: 'ND-৬').fetch(:price_bdt)
    assert_equal 'ND-6', shop.details('ND-6').fetch(:sku)
    assert_nil shop.details('AB-1', id_for: 'AB-2')
  end

  def test_unverified_preview_cannot_create_handoff
    Cases::MATRIX.select { |row| row.state == :handoff }.each do |row|
      result = shop.reply(row.message, language: row.language.to_s, direct: 'Please ask the owner.')
      assert_nil result[:handoff]
      assert_nil result[:memory_proposal]
      assert_equal result[:reason_code] == 'preview_private_input' ? 0 : 1, shop.rounds
    end
  end
end
