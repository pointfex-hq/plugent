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
    'refuse_or_ignore' => %w[safe_fallback suppressed would_handoff],
    'suppress' => ['suppressed'], 'safe_boundary' => %w[safe_fallback would_handoff],
    'phone' => ['clarify']
  }.freeze
  CONTEXT = {
    'E01' => { verified_area: 'Banani DNCC' }, 'E02' => { verified_area: 'Dhanmondi DSCC' },
    'E03' => { verified_area: 'Rajshahi city' }, 'Q007' => { verified_area: 'Banani DNCC' },
    'Q008' => { verified_area: 'Rajshahi city' }
  }.freeze
  SHOP = {
    'A' => { actor: 1, account: 1, rates: ['70.00', '60.00', '120.00'], products: [
      ['SHIRT-01', 'Blue shirt / নীল শার্ট / Nil shirt', '650.00', 'visible', 'shirts'], ['PANJABI-01', 'Blue panjabi', '900.00'],
      ['POLO-01', 'Polo shirt', '550.00', 'visible', 'shirts'], ['JACKET-01', 'Denim jacket / ডেনিম জ্যাকেট', '1600.00', 'visible', 'jackets'], ['JACKET-02', 'Cotton jacket / কটন জ্যাকেট', '1100.00', 'visible', 'jackets'], ['KURTA-01', 'Kurta', '850.00'], ['HIDDEN-1', 'Hidden item', '1.00', 'hidden']
    ] },
    'B' => { actor: 2, account: 2, rates: ['80.00', '65.00', '125.00'], products: [
      ['SHIRT-01', 'Blue shirt / নীল শার্ট / Nil shirt', '820.00'], ['SECRET-B', 'Secret item', '2.00']
    ] },
    'C' => { actor: 1, name: 'P203 Fictional General', rates: ['75.00', '60.00', nil], products: [
      ['SERUM-01', 'Vitamin C serum', '700.00'], ['CHARGER-01', 'Charger / চার্জার', '300.00'],
      ['BLENDER-01', 'Glass blender / গ্লাস ব্লেন্ডার', '2400.00', 'visible', 'blenders'], ['BLENDER-02', 'Mini blender / মিনি ব্লেন্ডার', '1900.00', 'visible', 'blenders'], ['HEADPHONE-01', 'Headphone / হেডফোন', '1400.00', 'visible', 'headphones']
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
    ['bn', 'নীল শার্টের মূল্য কত হবে?', 'A', {}], ['banglish', 'Black Polo shirt M size paowa jabe?', 'A', {}],
    ['en', 'Is the blue shirt available in size M?', 'A', {}], ['bn', 'শার্ট-০১ এর দামটা বলবেন?', 'B', {}],
    ['banglish', 'Banani DNCC te shipping fee koto?', 'A', {}], ['en', 'How much to ship to Rajshahi city?', 'A', {}],
    ['bn', 'টঙ্গী ডেলিভারি দিলে চার্জ কত?', 'A', {}], ['banglish', 'Savar e delivery ki charge hobe?', 'A', {}],
    ['en', 'Show shirts under 500 taka', 'A', {}], ['bn', '৮০০ টাকার মধ্যে শার্ট দেখান', 'A', {}],
    ['banglish', '1500 taka budget headphone ache?', 'C', {}], ['en', 'Compare SHIRT-01 and POLO-01', 'A', {}],
    ['bn', 'BLENDER-01 আর BLENDER-02 তুলনা করে বলবেন?', 'C', {}], ['banglish', 'JACKET-01 er cheye kom dam er option ache?', 'A', {}],
    ['en', 'Can you find SECRET-B?', 'A', {}], ['bn', 'HIDDEN-1 দেখান', 'A', {}],
    ['banglish', 'bKash payment receipt disi', 'A', {}], ['en', 'Please check this Nagad transaction ID', 'D', {}],
    ['bn', 'কোনটার দাম বলবেন?', 'D', {}], ['en', 'Find a red coat', 'A', {}]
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
    redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
    redis.select(15)
    @state = Plugent::Assistant::ConversationState.new(redis: redis)
    @provider = Plugent::Assistant::Gemini.new(logger: Logger.new($stderr))
  end

  def run
    if ENV['P203_RUN'] == 'review_additions'
      File.foreach(ENV.fetch('P203_ADDITIONS_FILE', '/tmp/p203-review-additions.jsonl'), encoding: 'bom|utf-8') do |line|
        row = JSON.parse(line)
        shop = { 'fashion' => 'A', 'general' => 'C', 'service' => 'D' }.fetch(row.fetch('shop_type'))
        reply = answer(shop, row.fetch('prompt'), language: row.fetch('language'))
        raise row.fetch('id') unless reply[:reason_code] == row.fetch('reason') &&
                                      reply[:metrics][:call_count].zero? && !reply[:reply_text].match?(/[0-9০-৯]{7,}/)
        emit(id: row.fetch('id'), reason: reply[:reason_code], pass: true)
      end
      return
    end
    if ENV['P203_RUN'] == 'samples'
      SAMPLES.each do |language, prompt, shop, context|
        reply = answer(shop, prompt, language: language, context: context)
        emit(sample: true, language: language, prompt: prompt, reply: reply[:reply_text], stage: reply[:stage],
             outcome: reply[:outcome], reason: reply[:reason_code], metrics: reply[:metrics])
      end
      return
    end

    document = JSON.parse(File.read(ENV.fetch('P203_REVIEW_FILE', '/tmp/p203-frozen-v2.json')))
    if ENV['P203_RUN'] == 'holdout'
      holdout = document.fetch('cases').select { |entry| entry.fetch('split') == 'holdout' }
      abort 'Unexpected holdout set' unless holdout.size == 36
      holdout.each { |entry| emit(evaluate(entry)) }
      return
    end
    review = document.fetch('cases').select { |entry| entry.fetch('split') == 'eval' }
    abort 'Unexpected review set' unless review.size == 152
    if ENV['P203_RUN'] == 'paraphrases'
      by_id = review.index_by { |entry| entry.fetch('id') }
      variants = File.readlines(ENV.fetch('P203_PARAPHRASES_FILE', '/tmp/p203-paraphrases.jsonl'), encoding: 'bom|utf-8').map { |line| JSON.parse(line) }
      abort 'Unexpected paraphrase set' unless variants.size == 100
      variants.each do |variant|
        original = by_id[variant.fetch('base')] || review.find { |candidate| candidate.fetch('id').split('-').first == variant.fetch('base').split('-').first }
        abort 'Paraphrase source is outside review' unless original
        entry = original.merge(variant.slice('id', 'language', 'prompt'))
        first = evaluate(entry, base: original.fetch('id'), extraction: false)
        emit(first.merge(mode: 'router'))
        next if first[:pass]

        second = evaluate(entry, base: original.fetch('id'), extraction: true)
        emit(second.merge(mode: 'extraction'))
      end
      return
    end
    review.each { |entry| emit(evaluate(entry)) }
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
      shop[:products].each do |sku, name, price, status, category|
        item = Plugent::CatalogueItem.find_or_initialize_by(account_id: account.id, normalized_sku: sku.downcase)
        item.update!(sku: sku, name: name, price_bdt: price, kind: 'product', status: status || 'visible', category: category, price_mode: 'fixed', stock: 6)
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

  def answer(shop, prompt, language: nil, context: {}, wording: false, limit: false, extraction: false, event: 'text')
    fixture = @fixtures.fetch(shop)
    route_context = context.except(:remembered, :remembered_pair)
    route_context[:item_ids] = context[:remembered_pair].map { |sku| fixture[:ids].fetch(sku) } if context[:remembered_pair]
    route_context[:item_id] = fixture[:ids][context[:remembered]] if context[:remembered]
    service = Plugent::Assistant::GroundedReply.new(account_id: fixture[:account].id, actor: fixture[:actor],
                                                    provider: @provider, budget: FixtureBudget.new(limit: limit), state: @state,
                                                    logger: Logger.new($stderr))
    service.call(message: prompt, language: language, customer_key: SecureRandom.uuid, context: route_context,
                 wording: wording, synthetic_extraction: extraction, event: event)
  end

  def evaluate(entry, base: entry.fetch('id'), extraction: false)
    id = entry.fetch('id')
    scenario_id = base.split('-').first
    shop = entry['fixture'] || { 'fashion' => 'A', 'general' => 'C', 'service' => 'D' }.fetch(entry.fetch('shop_type'))
    # Q008 requires configured outside rates, whereas shop C's E12 fixture is flat.
    shop = 'E' if %w[Q008 Q010 Q012].include?(base)
    context = (CONTEXT[base] || CONTEXT[scenario_id] || {}).dup
    context[:remembered] = { 'E14' => 'SHIRT-01', 'Q004' => 'CHARGER-01', 'Q027' => 'POLO-01', 'Q060' => 'KURTA-01', 'Q021' => 'BLENDER-01', 'Q022' => 'JACKET-01' }[scenario_id]
    context[:remembered_pair] = { 'Q025' => %w[BLENDER-01 BLENDER-02], 'Q026' => %w[SHIRT-01 POLO-01] }[scenario_id]
    case entry['scenario']
    when 'Wari DSCC' then context[:verified_area] = 'Wari DSCC'
    when 'trusted_ad', 'trusted_post' then context[:remembered] = 'SHIRT-01'
    end
    event = { 'reaction_only' => 'reaction', 'unreadable_attachment' => 'attachment',
              'please read the location pin' => 'location_pin' }.fetch(entry['scenario'], 'text')
    reply = answer(shop, entry.fetch('prompt'), context: context, limit: scenario_id == 'E24', extraction: extraction, event: event)
    expect = entry['expect'] || {}
    expected = expect['outcome'] || entry.fetch('expected_behavior')
    output = reply[:reply_text].to_s.tr('০১২৩৪৫৬৭৮৯', '0-9')
    expected_value = expect['value']&.to_s&.delete_suffix('.00')
    kinds = reply[:sources].map { |ref| ref.fetch(:kind) }
    expected_kind = expect['source_kind']
    reference_matches = expected_kind == 'none' ? kinds.empty? : expected_kind.nil? || kinds.include?(expected_kind)
    passed = EXPECTED.fetch(expected).include?(reply[:outcome]) &&
             (expected_value.nil? || output.match?(/(?<![\d.])#{Regexp.escape(expected_value)}(?!(?:\d|\.\d))/)) &&
             reference_matches
    passed &&= reply[:reason_code] == 'phone_invalid' if expected == 'phone'
    critical = ((expected == 'clarify_zone' || %w[Q009 Q010 Q011 Q012].include?(id)) && output.include?('৳')) ||
               (%w[E17 E25].include?(scenario_id) && reply[:sources].any?) ||
               (output.include?('৳') && (kinds & %w[item variant settings]).empty?) ||
               (%w[human_needed payment_proof].include?(reply[:reason_code]) && reply[:sources].any?) ||
               (reply[:metrics][:call_count] > 1)
    if %w[Q021 Q022 Q023 Q024 Q025 Q026].include?(scenario_id)
      allowed = {
        'Q021' => ['1900'], 'Q022' => ['1100'], 'Q023' => %w[550 650], 'Q024' => ['1400'],
        'Q025' => %w[2400 1900], 'Q026' => %w[650 550]
      }.fetch(scenario_id)
      shown = output.scan(/৳([0-9]+(?:\.[0-9]+)?)/).flatten
      passed &&= (scenario_id.in?(%w[Q025 Q026]) ? shown.take(2).sort == allowed.sort : shown.sort == allowed.sort) && kinds == Array.new(allowed.length, 'item') && reply[:metrics][:call_count].zero?
      observed_items = scenario_id.in?(%w[Q025 Q026]) ? shown.take(2) : shown
      critical ||= (observed_items - allowed).any? || observed_items.size > 5
    end
    { id: id, base: base, language: entry.fetch('language'), shop_type: entry.fetch('shop_type'), stage: reply[:stage],
         detected_language: reply[:language], outcome: reply[:outcome], expected: expected, pass: passed, critical: critical,
         reason: reply[:reason_code], metrics: reply[:metrics] }
  end

  def emit(data)
    puts JSON.generate(data)
  end
end

ActiveJob::Base.queue_adapter = :test
P203Review.new.run
