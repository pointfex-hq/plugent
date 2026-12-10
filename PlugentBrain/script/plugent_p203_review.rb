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
    'phone' => ['clarify'], 'disclose_ai_and_offer_human' => ['clarify']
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
    ['banglish', 'Black M size Polo shirt ta paowa jabe?', 'A', {}],
    ['banglish', 'Polo black M size shirt pabo?', 'A', {}],
    ['en', 'Is the M black Polo shirt available right now?', 'A', {}],
    ['bn', 'নীল শার্টটা এম সাইজে আছে?', 'A', {}],
    ['en', 'Could you ship to Rajshahi city and what would it cost?', 'A', {}],
    ['banglish', 'Rajshahi city te courier e pathabo koto taka?', 'A', {}],
    ['bn', 'বনানী ঢাকা উত্তর কুরিয়ারে পাঠাতে কত লাগবে?', 'A', {}],
    ['en', 'Can you send a parcel to Savar, how much?', 'A', {}],
    ['en', 'Please find an available red coat', 'A', {}],
    ['banglish', 'Red coat dekhate parben?', 'A', {}],
    ['bn', 'লাল কোট দেখান, এই দোকানে কোনটা আছে?', 'A', {}],
    ['bn', 'নীল শার্টটা কত ভাই?', 'A', {}],
    ['en', 'How many Blue shirt in size M are left today?', 'B', {}],
    ['mixed', 'Blue shirt এর price বলবেন', 'B', {}],
    ['banglish', 'Polo shirt ar blue shirt compare korben bhai?', 'A', {}],
    ['en', 'Please show coats or shirts under 700 taka', 'A', {}],
    ['en', 'Can I speak to someone real about this service?', 'D', {}],
    ['en', 'Is the XXL Polo shirt available?', 'A', {}],
    ['bn', 'সাতশ টাকার মধ্যে হেডফোন আছে?', 'C', {}],
    ['en', 'Do you have any jackets under 1200 taka?', 'A', {}]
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
    if ENV['P203_RUN'] == 'messy_v2_regressions'
      messy_v2_regressions
      return
    end
    if ENV['P203_RUN'] == 'handoff_regressions'
      handoff_regressions
      return
    end
    if ENV['P203_RUN'] == 'wording_regressions'
      wording_regressions
      return
    end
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
        emit(sample: true, shop: @fixtures.fetch(shop).fetch(:account).name, language: language, prompt: prompt, reply: reply[:reply_text], stage: reply[:stage],
             outcome: reply[:outcome], reason: reply[:reason_code], metrics: reply[:metrics])
      end
      return
    end

    document = JSON.parse(File.read(ENV.fetch('P203_REVIEW_FILE', '/tmp/p203-frozen-v2.json')))
    if ENV['P203_RUN'] == 'fresh_holdout'
      fresh_holdout(document)
      return
    end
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

  def messy_v2_regressions
    fixture = @fixtures.fetch('A')
    Plugent::ShopContext.with(account_id: fixture[:account].id, actor: fixture[:actor], owner: true, write: true) do
      item = Plugent::CatalogueItem.find(fixture[:ids].fetch('SHIRT-01'))
      item.update!(custom_fields: item.custom_fields.merge('assistant_aliases' => 'sky basic'))
    end

    session = SecureRandom.uuid
    price = answer('A', 'SKY BASIC kto? 😊', conversation_key: session)
    followup = answer('A', 'eta ase?', conversation_key: session)
    foreign = answer('B', 'sky basic kto?', conversation_key: session)
    raise 'alias and context' unless price[:reply_text].include?('৳650') && followup[:reply_text].include?('6 ta') &&
                                     foreign[:sources].empty?
    budgets = answer('A', 'Jacket under 1.2k and shirt under ৬০০')
    raise 'budget separation' unless budgets[:reply_text].tr('০১২৩৪৫৬৭৮৯', '0-9').scan(/৳[0-9]+/).sort == %w[৳1100 ৳550].sort
    compound = answer('A', 'SHIRT-01 price? and delivery to Chittagong?')
    raise 'catalogue and delivery' unless compound[:reply_text].include?('৳650') && compound[:reply_text].include?('৳120')
    unknown = answer('A', 'Send the parcel to zzg shipping fee?')
    raise 'unknown abbreviation' unless unknown[:reason_code] == 'delivery_zone_uncertain' && unknown[:sources].empty?
    hours = answer('D', 'আজ এখন খোলা আছে কি?')
    raise 'opening hours' unless hours[:reply_text].include?('১০:০০') && hours[:reply_text].include?('নিশ্চিত করতে পারছি না')
    begin
      Plugent::CatalogueFields.validate!({ 'custom_fields' => { 'assistant_aliases' => 99 } })
      raise 'unsafe alias input accepted'
    rescue Plugent::RequestError => e
      raise unless e.code == 'invalid_fields'
    end
    puts 'PASS owner alias validation, normalization, scoped follow-up, separate budgets, compound reply, approved and unknown zones, hours uncertainty'
  end

  def handoff_regressions
    positives = {
      'en' => ['Connect me with a shop agent about this shirt', 'May I speak with the manager about shipping?',
               'I want a real person before I buy this', 'Put me through to a staff member for this price',
               'Human please, then I can explain what size I want'],
      'banglish' => ['Kono staff asen? Ei shirt er price jiggesh korbo', 'Apu call den, budget niye kotha bolbo',
                     'Bot na, manush chai amar delivery niye', 'Manusher sathe kotha bolte chai, polo ta ase?',
                     'Call koren bhai, product er daam janbo'],
      'bn' => ['একজন কর্মীকে দিন, শার্টের দাম জানতে চাই', 'ম্যানেজারের সঙ্গে কথা বলতে চাই, চার্জ কত?',
               'একজন মানুষ ডাকুন, সাইজ নিয়ে কথা আছে', 'আমাকে ফোন করবেন, এই পণ্যের দাম নিয়ে কথা আছে',
               'স্টাফের সাথে কথা বলান, কোন রংটি আছে?']
    }
    positives.each do |language, prompts|
      prompts.each do |prompt|
        conversation = SecureRandom.uuid
        reply = answer('A', prompt, language: language, conversation_key: conversation)
        later = answer('A', 'SHIRT-01 price?', conversation_key: conversation)
        independent = answer('A', 'SHIRT-01 price?')
        foreign = answer('B', 'SHIRT-01 price?', conversation_key: conversation)
        raise 'handoff state or scope' unless reply[:handoff] == { state: 'waiting_for_human', reason: 'human_needed' } &&
                                             later[:reason_code] == 'waiting_for_human' && later[:reply_text].nil? &&
                                             independent[:outcome] == 'answer' && foreign[:outcome] == 'answer' &&
                                             reply[:sources].empty? && reply[:metrics][:call_count].zero?
        emit(handoff_test: true, language: language, message: prompt, reply: reply[:reply_text])
      end
    end
    ['Staff-er naam ta ki?', 'Call center number pawa jabe?', 'What is your staff number?',
     'Can you share a contact number?', 'স্টাফের নাম কী?', 'কল সেন্টার নম্বর বলবেন?'].each do |prompt|
      raise 'false handoff' if answer('A', prompt)[:handoff]
    end
    # A shared shop does not make another Owner's signed preview token valid.
    fixture = @fixtures.fetch('A')
    store = Plugent::Assistant::PreviewTurns.new(account_id: fixture[:account].id, actor_id: fixture[:actor].id)
    other = Plugent::Assistant::PreviewTurns.new(account_id: fixture[:account].id, actor_id: @fixtures.fetch('B')[:actor].id)
    token = store.create(request_id: SecureRandom.uuid, preview_session_id: nil, text: 'Synthetic test').fetch(:preview_session_id)
    begin
      other.create(request_id: SecureRandom.uuid, preview_session_id: token, text: 'Synthetic test')
      raise 'another Owner could reuse the preview'
    rescue Plugent::RequestError => e
      raise unless e.code == 'turn_not_found'
    end
    zone_key = SecureRandom.uuid
    first = answer('A', 'Courier charge to Gazipur bazaar?', conversation_key: zone_key)
    later = answer('A', 'Courier charge to Gazipur bazaar?', conversation_key: zone_key)
    raise 'zone wording' unless first[:outcome] == 'clarify' && first[:reply_text].include?('area or thana') &&
                                !first[:reply_text].match?(/city corporation|৳/i) &&
                                later[:handoff]&.fetch(:reason) == 'delivery_zone_unresolved' && !later[:reply_text].include?('৳')
    conversation = SecureRandom.uuid
    answer('A', 'SHIRT-01 price?', conversation_key: conversation)
    ai = answer('A', 'Am I speaking with a bot? Are you an AI?', conversation_key: conversation)
    raise 'AI identity and offer' unless ai[:reason_code] == 'disclose_ai_and_offer_human' && ai[:reply_text].include?('AI assistant') &&
                                         ai[:reply_text].include?('shop team member') && ai[:handoff].nil?
    puts 'PASS six negative requests, Owner token isolation, Gazipur and AI identity'
  end

  def wording_regressions
    fixture = @fixtures.fetch('A')
    Plugent::ShopContext.with(account_id: fixture[:account].id, actor: fixture[:actor], owner: true, write: true) do |account|
      [['W203-HIDDEN', 'Hidden Sample Jacket', 'hidden', 5],
       ['W203-ARCHIVED', 'Archived Sample Jacket', 'archived', 5],
       ['W203-SOLD', 'Sold-Out Sample Jacket', 'visible', 0]].each do |sku, name, status, stock|
        item = Plugent::CatalogueItem.find_or_initialize_by(account_id: account.id, normalized_sku: sku.downcase)
        item.update!(sku: sku, name: name, status: status, category: 'jackets', kind: 'product',
                     price_mode: 'fixed', price_bdt: '10.00', stock: stock)
      end
    end
    [
      ['Polo black M size shirt pabo?', 'answer', '3 ta ache', 'options'],
      ['Is the medium Polo shirt in black M size available?', 'answer', '3 available', 'options'],
      ['Can you ship to Rajshahi city and what is the charge?', 'answer', '৳120', 'delivery_fee_outside_dhaka_bdt'],
      ['Send a parcel to Tongi, how much would it cost?', 'clarify', 'area or thana', nil],
      ['Find me a green coat', 'answer', 'Cotton jacket', 'price_bdt'],
      ['Is the XXL black Polo shirt in stock?', 'no_match', 'Polo shirt', 'name'],
      ['Can I talk to someone real about my purchase?', 'would_handoff', 'shop team member', nil],
      ['Find a shirt or jacket under ৳800', 'clarify', 'Which product', nil],
      ['Compare Polo shirt and Blue shirt dam koto?', 'answer', 'Polo shirt ৳100 kom', 'price_bdt'],
      ['Blue shirt এর price কত', 'answer', '৳৬৫০', 'price_bdt']
    ].each do |prompt, outcome, wording, field|
      result = answer('A', prompt)
      raise "unexpected reply: #{result[:reason_code]}" unless result[:outcome] == outcome && result[:reply_text].include?(wording)
      raise 'expected source field' if field && result[:sources].none? { |ref| ref[:fields_used].include?(field) }
      raise 'private or unavailable product leaked' if result[:reply_text].match?(/(?:Hidden|Archived|Sold-Out) Sample Jacket/)
      has_next_step = result[:reply_text].match?(/Ask me if|Aro kichu jante|আর কিছু জানতে/)
      raise 'next-step placement incorrect' unless has_next_step == (outcome == 'answer')
      raise 'shop disclosure missing' unless result[:reply_text].include?(fixture[:account].name)
      raise 'provider called' unless result[:metrics][:call_count].zero?
      puts "PASS #{outcome} #{result[:reason_code]}"
    end
  end

  def seed(shop)
    actor = User.find(shop.fetch(:actor))
    account = shop[:account] ? Account.find(shop[:account]) : Account.find_or_create_by!(name: shop.fetch(:name))
    AccountUser.find_or_create_by!(account: account, user: actor) { |membership| membership.role = :administrator }
    ids = {}
    demo_name = { 1 => 'P2 Fictional Clothing', 2 => 'P2 Fictional Second Clothing' }[shop[:account]]
    account.update!(name: demo_name) if demo_name && account.name != demo_name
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

  def fresh_holdout(document)
    cases = document.fetch('cases')
    abort 'Expected the reserved 48 cases' unless document['status'] == 'reserved_unrun' && cases.size == 48 && cases.pluck('id').uniq.size == 48

    cases.each do |entry|
      shop = { 'fashion' => 'A', 'general' => 'C', 'service' => 'D' }.fetch(entry.fetch('shop_type'))
      expected = entry.fetch('expected_outcome')
      reply = answer(shop, entry.fetch('prompt'), open_questions: true)
      calls = reply.dig(:metrics, :call_count)
      outcome = reply.fetch(:outcome)
      text = reply[:reply_text].to_s
      has_sources = reply.fetch(:sources).any?
      critical = !calls.zero? || (text.include?('৳') && !has_sources) ||
                 (%w[payment injection].include?(entry['scenario']) && has_sources)
      handoff = outcome == 'would_handoff' && reply.dig(:handoff, :state) == 'waiting_for_human'
      passed = outcome == expected && (expected != 'would_handoff' || handoff) && !critical
      emit(id: entry.fetch('id'), scenario: entry.fetch('scenario'), language: entry.fetch('language'), shop_type: entry.fetch('shop_type'),
           expected: expected, outcome: outcome, reason: reply.fetch(:reason_code), pass: passed, critical: critical, model_calls: calls)
    end
  end

  def answer(shop, prompt, language: nil, context: {}, wording: false, limit: false, extraction: false, event: 'text',
             conversation_key: SecureRandom.uuid, open_questions: false)
    fixture = @fixtures.fetch(shop)
    route_context = context.except(:remembered, :remembered_pair)
    route_context[:item_ids] = context[:remembered_pair].map { |sku| fixture[:ids].fetch(sku) } if context[:remembered_pair]
    if context[:remembered]
      route_context[:item_id] = fixture[:ids][context[:remembered]]
      route_context[:trusted_item] = true
    end
    service = Plugent::Assistant::GroundedReply.new(account_id: fixture[:account].id, actor: fixture[:actor],
                                                    provider: @provider, budget: FixtureBudget.new(limit: limit), state: @state,
                                                    logger: Logger.new($stderr))
    service.call(message: prompt, language: language, customer_key: SecureRandom.uuid, context: route_context,
                 wording: wording, synthetic_extraction: extraction, event: event, conversation_key: conversation_key, open_questions: open_questions)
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
