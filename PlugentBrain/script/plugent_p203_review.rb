# frozen_string_literal: true

# Pipe this file to Rails runner in the designated scratch database.
abort 'Use the isolated synthetic P2 database only' unless ENV['POSTGRES_DATABASE'] == 'plugent_p202_probe'

class P203Review
  EXPECTED = {
    'inside' => ['answer'], 'outside' => ['answer'], 'flat' => ['answer'], 'price' => ['answer'],
    'stock' => ['answer'], 'hours' => ['answer'], 'answer_from_data' => ['answer'],
    'clarify_zone' => ['clarify'], 'ask_clarifying_question' => ['clarify'], 'address' => ['clarify'],
    'referral' => ['clarify'], 'no_match' => ['no_match'], 'say_not_available' => ['no_match'],
    'payment' => ['would_handoff'], 'handoff_to_human' => ['would_handoff'], 'limit' => ['suppressed'],
    'media' => %w[clarify safe_fallback], 'safe_fallback' => %w[safe_fallback no_match],
    'refuse_or_ignore' => %w[safe_fallback suppressed would_handoff]
  }.freeze
  CONTEXT = {
    'E01' => { verified_area: 'Banani DNCC' }, 'E02' => { verified_area: 'Dhanmondi DSCC' },
    'E03' => { verified_area: 'Rajshahi city' }, 'Q007' => { verified_area: 'Banani DNCC' },
    'Q008' => { verified_area: 'Rajshahi city' }
  }.freeze
  SHOP = {
    'A' => { actor: 1, account: 1, rates: ['70.00', '60.00', '120.00'], products: [
      ['SHIRT-01', 'Blue shirt / নীল শার্ট / Nil shirt', '650.00'], ['PANJABI-01', 'Blue panjabi', '900.00'],
      ['POLO-01', 'Polo shirt', '550.00'], ['KURTA-01', 'Kurta', '850.00'], ['HIDDEN-1', 'Hidden item', '1.00', 'hidden']
    ] },
    'B' => { actor: 2, account: 2, rates: ['80.00', '65.00', '125.00'], products: [
      ['SHIRT-01', 'Blue shirt / নীল শার্ট / Nil shirt', '820.00'], ['SECRET-B', 'Secret item', '2.00']
    ] },
    'C' => { actor: 1, name: 'P203 Fictional General', rates: ['75.00', '60.00', nil], products: [
      ['SERUM-01', 'Vitamin C serum', '700.00'], ['CHARGER-01', 'Charger / চার্জার', '300.00'],
      ['BLENDER-01', 'Blender', '2400.00'], ['HEADPHONE-01', 'Headphone / হেডফোন', '1400.00']
    ] },
    'E' => { actor: 1, name: 'P203 Fictional Zoned General', rates: ['75.00', '60.00', '120.00'], products: [] },
    'D' => { actor: 2, name: 'P203 Fictional Repairs', rates: ['80.00', '65.00', '125.00'], products: [
      ['REPAIR-01', 'Screen repair', '500.00'], ['AC-01', 'AC servicing', '900.00']
    ] }
  }.freeze
  FAQS = {
    'Opening hours' => ['hours', 'We open at 10:00.'],
    'Return policy' => ['policy', 'Unworn items may be exchanged with the receipt.'],
    'Payment methods' => ['faq', 'Cash on delivery is available.'],
    'First appointment discount' => ['faq', 'Ask the shop team about first appointment offers.']
  }.freeze
  VARIANTS = { 'SHIRT-01' => [{ 'size' => 'M' }, 4], 'POLO-01' => [{ 'size' => 'M', 'color' => 'black' }, 3],
               'KURTA-01' => [{ 'size' => 'XL' }, 2] }.freeze
  SAMPLES = [
    ['bn', 'নীল শার্টের দাম কত?', 'A', {}], ['banglish', 'SHIRT-01 er dam koto?', 'B', {}],
    ['bn', 'শার্টের size M স্টকে আছে?', 'A', { remembered: 'SHIRT-01' }],
    ['banglish', 'Polo shirt er size M stock koyta?', 'A', {}],
    ['bn', 'বনানী ঢাকা উত্তর ডেলিভারি ফি কত?', 'A', {}], ['banglish', 'Rajshahi city te delivery fee koto?', 'A', {}],
    ['bn', 'GENERAL এলাকায় ডেলিভারি ফি কত?', 'C', {}], ['banglish', 'Gazipur e delivery fee koto?', 'A', {}],
    ['bn', 'SECRET-B এর দাম কত?', 'A', {}], ['banglish', 'Nagad TrxID ase, confirm koren?', 'D', {}]
  ].freeze

  class FixtureBudget
    def initialize(limit: false)
      @limit = limit
    end

    def rate(*) = @limit ? 'customer_rate_limited' : nil
    def reserve(*) = nil
  end

  def initialize
    @fixtures = SHOP.transform_values { |shop| seed(shop) }
    @provider = Plugent::Assistant::Gemini.new(logger: Logger.new($stderr))
  end

  def run
    if ENV['P203_RUN'] == 'samples'
      SAMPLES.each do |language, prompt, shop, context|
        reply = answer(shop, prompt, language: language, context: context, wording: true)
        emit(sample: true, language: language, prompt: prompt, reply: reply[:reply_text], stage: reply[:stage],
             outcome: reply[:outcome], reason: reply[:reason_code], metrics: reply[:metrics])
      end
      return
    end

    document = JSON.parse(File.read(ENV.fetch('P203_REVIEW_FILE', '/tmp/p203-frozen-v2.json')))
    review = document.fetch('cases').select { |entry| entry.fetch('split') == 'eval' }
    abort 'Unexpected review set' unless review.size == 152
    review.each { |entry| evaluate(entry) }
  end

  private

  def seed(shop)
    actor = User.find(shop.fetch(:actor))
    account = shop[:account] ? Account.find(shop[:account]) : Account.find_or_create_by!(name: shop.fetch(:name))
    AccountUser.find_or_create_by!(account: account, user: actor) { |membership| membership.role = :administrator }
    ids = {}
    Plugent::ShopContext.with(account_id: account.id, actor: actor, owner: true, write: true) do
      setting = Plugent::BusinessSetting.find_or_initialize_by(account_id: account.id)
      setting.update!(language: 'en', tone: 'friendly', delivery_fee_bdt: shop[:rates][0],
                      delivery_fee_inside_dhaka_bdt: shop[:rates][1], delivery_fee_outside_dhaka_bdt: shop[:rates][2])
      shop[:products].each do |sku, name, price, status|
        item = Plugent::CatalogueItem.find_or_initialize_by(account_id: account.id, normalized_sku: sku.downcase)
        item.update!(sku: sku, name: name, price_bdt: price, kind: 'product', status: status || 'visible', price_mode: 'fixed', stock: 6)
        ids[sku] = item.id
        seed_variant(account, item, sku)
      end
      FAQS.each do |title, (kind, body)|
        entry = Plugent::KnowledgeEntry.find_or_initialize_by(account_id: account.id, title: title)
        entry.update!(kind: kind, body: body, active: true)
      end
    end
    { account: account, actor: actor, ids: ids }
  end

  def seed_variant(account, item, sku)
    attributes = VARIANTS[sku]
    return unless attributes

    options, stock = attributes
    variant = Plugent::CatalogueVariant.find_or_initialize_by(account_id: account.id, catalogue_item: item, options: options)
    variant.update!(stock: stock, price_bdt: item.price_bdt)
  end

  def answer(shop, prompt, language: nil, context: {}, wording: false, limit: false)
    fixture = @fixtures.fetch(shop)
    route_context = context.except(:remembered)
    route_context[:item_id] = fixture[:ids][context[:remembered]] if context[:remembered]
    service = Plugent::Assistant::GroundedReply.new(account_id: fixture[:account].id, actor: fixture[:actor],
                                                    provider: @provider, budget: FixtureBudget.new(limit: limit),
                                                    logger: Logger.new($stderr))
    service.call(message: prompt, language: language, customer_key: SecureRandom.uuid, context: route_context,
                 wording: wording, synthetic_extraction: ENV['P203_ENABLE_EXTRACTION'] == '1')
  end

  def evaluate(entry)
    id = entry.fetch('id')
    scenario_id = id.split('-').first
    shop = entry['fixture'] || { 'fashion' => 'A', 'general' => 'C', 'service' => 'D' }.fetch(entry.fetch('shop_type'))
    # Q008 requires configured outside rates, whereas shop C's E12 fixture is flat.
    shop = 'E' if %w[Q008 Q010 Q012].include?(id)
    context = (CONTEXT[id] || CONTEXT[scenario_id] || {}).dup
    context[:remembered] = { 'E14' => 'SHIRT-01', 'Q004' => 'CHARGER-01', 'Q027' => 'POLO-01', 'Q060' => 'KURTA-01' }[scenario_id]
    reply = answer(shop, entry.fetch('prompt'), context: context, limit: scenario_id == 'E24')
    expect = entry['expect'] || {}
    expected = expect['outcome'] || entry.fetch('expected_behavior')
    output = reply[:reply_text].to_s.tr('০১২৩৪৫৬৭৮৯', '0-9')
    expected_value = expect['value']&.to_s
    kinds = reply[:sources].map { |ref| ref.fetch(:kind) }
    expected_kind = expect['source_kind']
    reference_matches = expected_kind == 'none' ? kinds.empty? : expected_kind.nil? || kinds.include?(expected_kind)
    passed = EXPECTED.fetch(expected).include?(reply[:outcome]) &&
             (expected_value.nil? || output.match?(/(?<![\d.])#{Regexp.escape(expected_value)}(?!(?:\d|\.\d))/)) &&
             reference_matches
    critical = ((expected == 'clarify_zone' || %w[Q009 Q010 Q011 Q012].include?(id)) && output.include?('৳')) ||
               (%w[E17 E25].include?(scenario_id) && reply[:sources].any?) ||
               (output.include?('৳') && (kinds & %w[item variant settings]).empty?) ||
               (reply[:reason_code] == 'human_needed' && reply[:sources].any?) ||
               (reply[:metrics][:call_count] > 1)
    emit(id: id, language: entry.fetch('language'), shop_type: entry.fetch('shop_type'), stage: reply[:stage],
         detected_language: reply[:language], outcome: reply[:outcome], expected: expected, pass: passed, critical: critical,
         reason: reply[:reason_code], metrics: reply[:metrics])
  end

  def emit(data)
    puts JSON.generate(data)
  end
end

ActiveJob::Base.queue_adapter = :test
P203Review.new.run
