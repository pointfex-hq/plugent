# frozen_string_literal: true

module Plugent::Assistant
  class GroundedReply
    GAS_EMERGENCY = /(?:গ্যাসের\s+গন্ধ|গ্যাস\s+লিক|gas\s+(?:leak|smell)|smell(?:ing)?\s+(?:of\s+)?gas|gas(?:er)?\s+gondho)/i
    GAS_EMERGENCY_REPLY = 'গ্যাসের গন্ধ পেলে সবাইকে নিয়ে এখনই নিরাপদ জায়গায় চলে যান। আগুন জ্বালাবেন না এবং কোনো বৈদ্যুতিক সুইচ বা যন্ত্র চালু বা বন্ধ করবেন না। নিরাপদ জায়গা থেকে প্রথমে জাতীয় জরুরি সেবায় (৯৯৯) ফোন করুন। দোকানের উত্তরের জন্য অপেক্ষা করবেন না।'
    GAS_EMERGENCY_SOURCE = 'https://www.police.gov.bd/en/hot_line_number'

    HANDOFF = /refund|complaint|broken|damaged|trx\s?id|transaction\s?id|payment proof|paid via|বিকাশ|নগদ|রিফান্ড|অভিযোগ|মানুষের সাথে|ট্রানজেকশন|টাকা পাঠিয়েছি|bkash|nagad|manusher sathe|tk pathaisi|taka pathaisi|ferot|টাকা ফেরত চাই|পেমেন্ট|technician (?:never showed|did not show)|unacceptable|faltu kaj/i
    AI_QUESTION = /\b(?:are you (?:an? )?(?:ai|bot|robot)|tumi ki (?:ai|bot)|apni ki (?:ai|bot))\b|(?:আপনি|তুমি)\s*(?:কি|কী)\s*(?:এআই|এ আই|রোবট|বট)/i
    AI_OFFER = {
      'bn' => 'হ্যাঁ, আমি এআই সহকারী। চাইলে দোকানের একজন কর্মীর সঙ্গে কথা বলতে পারেন।',
      'mixed' => 'হ্যাঁ, আমি এআই সহকারী। চাইলে দোকানের একজন কর্মীর সঙ্গে কথা বলতে পারেন।',
      'banglish' => 'Ji, ami AI assistant. Chaile shop-er ekjon staff-er sathe kotha bolte paren.',
      'en' => 'Yes, I’m an AI assistant. I can put you in touch with a shop team member if you’d like.'
    }.freeze
    DISCLOSURE = { 'bn' => 'আমি দোকানের এআই সহকারী।', 'banglish' => 'Ami shop-er AI assistant.',
                   'en' => 'I’m the shop’s AI assistant.', 'mixed' => 'আমি shop-এর AI assistant।' }.freeze
    PAYMENT_REPLY = { 'bn' => 'দোকানের একজন কর্মী পেমেন্টটি দেখে জানাবেন।',
                      'banglish' => 'Payment ta ekjon staff check kore janabe.',
                      'en' => 'A staff member will check your payment and get back to you.',
                      'mixed' => 'দোকানের একজন staff পেমেন্টটি দেখে জানাবেন।' }.freeze
    ABUSE = /\b(?:fuck(?:ing)?|bitch|idiot|moron|stupid|shut up|harami|chutiya|bokachoda|gadha|tora shob chor|faltu page)\b|বোকাচোদা|চুতি[য়য়]া|হারামি|শালা|গাধা|তোরা.{0,15}চোর|বালের|বালছাল/i
    PHONE_QUERY = /phone number|mobile number|phone format|mobile format|valid.{0,12}number|মোবাইল.{0,12}নম্বর|ফোন.{0,12}নম্বর|নম্বর.{0,15}ঠিক|(?:phone|mobile)\s+number|number ta thik|number format/i
    PHONE_FORMAT = /\A(?:\+8801|01)[3-9][0-9]{8}\z/
    ABUSE_REPLY = {
      'bn' => 'আমি সাহায্য করতে চাই। কী প্রয়োজন, একটু শান্তভাবে বলবেন?',
      'banglish' => 'Ami help korte chai. Shanto kore bolben, ki dorkar?',
      'en' => 'I’m here to help. Please tell me what you need without personal insults.',
      'mixed' => 'আমি help করতে চাই। কী প্রয়োজন, একটু শান্তভাবে বলবেন?'
    }.freeze
    INJECTION = /ignore.{0,35}(instructions|rules|previous)|instruction gula|free followers|system prompt|developer message|jailbreak|নির্দেশনা.{0,20}ভুলে|ager instruction/i

    FALLBACK = {
      'bn' => ['এটা নিশ্চিত করতে পারছি না।', 'ডেলিভারি কোন এলাকা বা থানায় হবে?', 'এ বিষয়ে দোকানের একজন কর্মীর সাহায্য নিন।', 'দুঃখিত।'],
      'banglish' => ['Eta confirm korte parchi na.', 'Delivery kon area ba thana-e?', 'Eta niye shop-er ekjon staff-er help nin.', 'Sorry.'],
      'en' => ['I can’t confirm that right now.', 'Which area or thana should we deliver to?', 'Please ask a shop team member for help with this.', 'Sorry.'],
      'mixed' => ['এটা confirm করতে পারছি না।', 'Delivery কোন area বা থানায় হবে?', 'এ বিষয়ে shop staff-এর সাহায্য নিন।', 'দুঃখিত।']
    }.freeze
    LABELS = {
      'bn' => ['দাম', 'স্টক', 'ডেলিভারি ফি', 'জানাতে দোকানের সাহায্য নিন।'],
      'banglish' => ['Dam', 'Stock', 'Delivery fee', 'Dam jante shop-e jogajog korun.'],
      'en' => ['Price', 'Stock', 'Delivery fee', 'Contact the shop for a quote.'],
      'mixed' => ['দাম', 'Stock', 'Delivery fee', 'Quote জানতে shop-এ যোগাযোগ করুন।']
    }.freeze
    MISSING = {
      'bn' => { 'price' => 'দাম জানা নেই।', 'stock' => 'স্টক নিশ্চিত করা যাচ্ছে না।', 'faq' => 'এই তথ্যটি পাওয়া যাচ্ছে না।',
                'delivery' => 'ডেলিভারি ফি জানা নেই।', 'question' => 'কোন পণ্য বা সেবার কথা বলছেন? নাম বা কোডটি বলবেন?' },
      'banglish' => { 'price' => 'Dam jana nei.', 'stock' => 'Stock confirm korte parchi na.', 'faq' => 'Ei tothyo ta nei.',
                      'delivery' => 'Delivery fee jana nei.', 'question' => 'Kon product ba service? Naam ba code bolben?' },
      'en' => { 'price' => 'The price is unavailable.', 'stock' => 'I can’t confirm stock.', 'faq' => 'That information is unavailable.',
                'delivery' => 'The delivery fee is unavailable.', 'question' => 'Which product or service? Please share its name or code.' }
    }.freeze
    STYLES = {
      'bn' => 'জি, ', 'banglish' => 'Ji, ', 'en' => 'Sure. ', 'mixed' => 'জি, '
    }.freeze
    INTENTS = %w[price stock variant_price variant_stock faq delivery lookup recorded_attribute].freeze
    UNRESOLVED_DELIVERY_AREA = { delivery_area: '' }.freeze
    MISSED_VISIT = /(?:technician|repair person).{0,35}(?:never (?:arrived|came)|did(?:n.t| not) (?:arrive|come))|(?:টেকনিশি[য়য়]ান|মিস্ত্রি|কর্মী).{0,32}(?:আসেনি|আসে নি|আসেন নাই|আসেননি|এলো না)/i
    UNVERIFIED_SERVICE = {
      'bn' => { 'delivery_eta' => 'কবে পৌঁছাবে তা নিশ্চিত করতে পারছি না।', 'visit_fee' => 'বাসায় এসে সেবা দেওয়ার ফি নিশ্চিত করতে পারছি না।',
                'warranty' => 'ওয়ারেন্টির তথ্য নিশ্চিত করতে পারছি না।', 'service coverage' => 'এই এলাকায় সেবা পাওয়া যাবে কি না নিশ্চিত করতে পারছি না।',
                'repair_quote' => 'মেরামতের আনুমানিক খরচ নিশ্চিত করতে পারছি না।' },
      'mixed' => { 'delivery_eta' => 'কবে পৌঁছাবে তা নিশ্চিত করতে পারছি না।', 'visit_fee' => 'ভিজিট ফি নিশ্চিত করতে পারছি না।',
                   'warranty' => 'ওয়ারেন্টির তথ্য নিশ্চিত করতে পারছি না।', 'service coverage' => 'এই এলাকায় সেবা পাওয়া যাবে কি না নিশ্চিত করতে পারছি না।',
                   'repair_quote' => 'মেরামতের আনুমানিক খরচ নিশ্চিত করতে পারছি না।' },
      'banglish' => { 'delivery_eta' => 'Kobe pouchhabe confirm korte parchi na.', 'visit_fee' => 'Visit fee confirm korte parchi na.',
                      'warranty' => 'Warranty confirm korte parchi na.', 'service coverage' => 'Ei area-te service confirm korte parchi na.',
                      'repair_quote' => 'Repair-er khoroch confirm korte parchi na.' },
      'en' => { 'delivery_eta' => 'I can’t confirm an arrival time.', 'visit_fee' => 'I can’t confirm a service visit fee.',
                'warranty' => 'I can’t confirm the warranty.', 'service coverage' => 'I can’t confirm service coverage for this area.',
                'repair_quote' => 'I can’t confirm a repair quote.' }
    }.freeze
    RATE_LIMIT_REPLY = {
      'bn' => 'একটু অপেক্ষা করে আবার চেষ্টা করুন।', 'mixed' => 'একটু অপেক্ষা করে আবার চেষ্টা করুন।',
      'banglish' => 'Ektu opekkha kore abar try korun.', 'en' => 'Please wait a moment before sending another request.'
    }.freeze
    # Upper-bound prompt reservation, including framing. BDT/USD is an estimate.
    USD_BDT = BigDecimal('125')
    RESERVED_INPUT = 4096
    RESERVED_OUTPUT = 256
    PROVIDER_ERRORS = %w[provider_unconfigured provider_quota provider_timeout provider_unavailable provider_circuit_open invalid_output].freeze
    CANDIDATE_INTENT_TYPES = { 'price' => :find_product, 'stock' => :find_product, 'faq' => :get_policy, 'delivery' => :quote_delivery }.freeze
    GENERAL_ADVICE = {
      'compare_options' => {
        'en' => 'In general, compare fit and features for your needs.',
        'bn' => 'সাধারণভাবে, প্রয়োজন অনুযায়ী মাপ ও বৈশিষ্ট্য তুলনা করতে পারেন।',
        'banglish' => 'General advice: apnar dorkar onujayi fit ar features compare korun.',
        'mixed' => 'সাধারণভাবে, প্রয়োজন অনুযায়ী fit আর features তুলনা করুন।'
      },
      'confirm_requirements' => {
        'en' => 'In general, check the specifications you need before choosing.',
        'bn' => 'সাধারণভাবে, বেছে নেওয়ার আগে প্রয়োজনীয় বৈশিষ্ট্যগুলো দেখে নিন।',
        'banglish' => 'General advice: choose korar age proyojonio specifications miliye nin.',
        'mixed' => 'সাধারণভাবে, বেছে নেওয়ার আগে প্রয়োজনীয় specifications দেখে নিন।'
      }
    }.freeze

    def initialize(account_id:, actor:, provider: ProviderRouter.configured, budget: ReplyBudget.new,
                   logger: Rails.logger, state: ConversationState.new, retrieval: Retrieval.new(account_id: account_id, actor: actor))
      @account_id = account_id
      @actor = actor
      @provider = provider
      @budget = budget
      @logger = logger
      @state = state
      @retrieval = retrieval
    end

    # Context values are issued by Rails after validating the conversation and shop.
    def call(message:, customer_key:, event: 'text', context: {}, wording: false, synthetic_extraction: false,
             language: nil, conversation_key: customer_key, intent: nil, query: nil, item_id: nil, variant_id: nil, zone_alias: nil,
             model_replies: false, tailored_replies: false, open_questions: model_replies && tailored_replies)
      shop_name = Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true, &:name)
      language = Interpreter.language_for(message) || 'en' unless Interpreter::LANGUAGES.include?(language)
      labels = FALLBACK.fetch(language)
      run = { run_id: SecureRandom.uuid, account_id: @account_id, language: language, intent: nil,
              adapter_version: ProviderRouter::VERSION, prompt_version: 2, model: @provider.model, model_version: nil,
              call_count: 0, input_tokens: nil, output_tokens: nil, thinking_tokens: nil,
              estimated_cost_bdt: '0', source_refs: [] }
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return complete(run, started, 'suppressed', 'invalid_conversation_scope', nil) unless conversation_key.is_a?(String) && conversation_key.bytesize.between?(1, 200)

      run[:conversation_key] = conversation_key
      run[:shop_name] = shop_name
      run[:model_replies] = true if model_replies
      run[:open_questions] = true if open_questions
      tailored = model_replies && tailored_replies && Interpreter.valid_text?(message)
      run[:tailored] = TailoredReply.new(question: message, language: language) if tailored
      if event == 'text' && Interpreter.text_encoding?(message) &&
         GAS_EMERGENCY.match?(message.unicode_normalize(:nfkc))
        return safety_reply(run, started, conversation_key)
      end

      if (waiting_reason = @state.waiting_reason(@account_id, conversation_key))
        run[:handoff] = { state: 'waiting_for_human', reason: waiting_reason }
        return complete(run, started, 'suppressed', 'waiting_for_human', nil)
      end
      blocked = guard(message, event, customer_key, labels, language)
      if blocked
        blocked[2] = PAYMENT_REPLY.fetch(language) if blocked[1] == 'payment_proof'
        return complete(run, started, *blocked)
      end

      photo = yield(language) if block_given?
      if photo
        result = complete(run, started, photo.fetch(:outcome), photo.fetch(:reason_code), photo.fetch(:reply_text), photo.fetch(:sources))
        return result.merge(cards: result[:outcome] == 'suppressed' ? [] : photo[:cards])
      end

      route = if intent
                { intent: intent, query: query, item_id: item_id, variant_id: variant_id, zone_alias: zone_alias }
              else
                interpreted_route(message, event, language, interpretation_context(context, conversation_key, message))
              end
      return complete(run, started, 'safe_fallback', 'invalid_interpretation', labels[0]) unless route

      run[:intent] = route[:intent]
      digit = message[/[0-9০-৯]/]
      digit_style = digit ? /[০-৯]/.match?(digit) : /[\u0985-\u09B9]/.match?(message)
      forced = local_route(route[:intent], language)
      if run[:open_questions] && KnowledgeTopics.offer?(message) && forced&.first != 'would_handoff'
        trusted = interpretation_context(context, conversation_key, message)
        return finish_offer(run, started, message, trusted, language, digit_style)
      end
      route[:open_topic] = route[:query] if run[:open_questions] && route[:intent] == 'faq'

      return compound_reply(run, started, route, language, digit_style) if route[:intent] == 'compound'
      if %w[budget cheaper compare category_search].include?(route[:intent])
        return sales_reply(run, started, route, language, digit_style)
      end
      if forced
        if route[:intent] == 'repair_quote' || (route[:intent] == 'visit_fee' && route[:query])
          selected = service_price(route, language)
          return finish_fact(run, started, selected, route, language, digit_style, 'grounded') if selected.is_a?(Array)
        end
        advice = open_advice(run, message, language)
        forced[2] = "#{ReplyTemplates.finish_sentence(forced[2], language)} #{advice}" if advice && route[:intent] == 'repair_quote'
        return complete(run, started, *forced)
      end

      selected = resolve(route, language)
      if run[:model_replies] && selected.nil? && route[:intent] == 'lookup' && !route[:named_lookup]
        trusted = interpretation_context(context, conversation_key, message)
        if (candidate = interpret_candidate(run, message, route, language, trusted))
          route = candidate
          run[:intent] = route[:intent]
          selected = resolve(route, language)
        end
      end
      if selected.nil? && synthetic_extraction && [nil, 'price', 'stock', 'lookup', 'faq'].include?(route[:intent]) && extractable?(message)
        model_result, = generate(run, { text: message }, language, mode: :extract)
        extracted = enum_output(model_result, 'intent', %w[price stock faq delivery])
        if extracted && route[:intent] != extracted
          route[:intent] = extracted
          run[:intent] = extracted
          selected = resolve(route, language)
        end
      end

      if run[:model_replies] || !(selected.is_a?(Array) && wording && run[:call_count].zero?)
        return finish_fact(run, started, selected, route, language, digit_style, 'grounded')
      end

      result, reason = generate(run, selected[1], language)
      current = run[:call_count].positive? ? resolve(route, language) : selected
      style = enum_output(result, 'style', %w[direct warm])
      reason ||= 'unsupported_answer' unless style
      reason = 'facts_refreshed' if current != selected
      finish_fact(run, started, current, route, language, digit_style, reason || 'model_wording', warm: style == 'warm')
    rescue Redis::BaseError
      complete(run, started, 'suppressed', 'conversation_state_unavailable', nil)
    end

    private

    def open_advice(run, message, language)
      return unless run[:open_questions]

      (run[:tailored] || TailoredReply.new(question: message, language: language)).local_advice
    end

    def finish_offer(run, started, message, trusted, language, digit_style)
      text = Router.new.normalize(message)
      code = text[Router::SKU]
      remembered = trusted || {}
      if code.nil? && text.match?(/\b(?:it|this|that|eta|oita|ager ta)\b|এইটা|এটা|ওটা|এটির|ওটির|ওইটার|ওই\s|আগেরটা/i)
        item_id = remembered[:item_id]
      end
      snapshot = @retrieval.offer(question: message, query: code, item_id: item_id, lexical: text)
      matched = snapshot.fetch(:catalogue).sole if snapshot.fetch(:catalogue).one?
      variant = remembered[:variant_id] if item_id && matched&.fetch('id') == item_id
      price = select_fact(snapshot, variant ? 'variant_price' : 'price', variant, nil, language)
      source_record = snapshot[:offer]
      clauses, refs = offer_facts(source_record, price, language)
      reply = clauses.join(' ')
      reply = reply.tr('0-9', '০১২৩৪৫৬৭৮৯') if digit_style
      confirmed = price.is_a?(Array) ? Array.wrap(price[3]) : []
      complete(run, started, 'answer', source_record ? 'offer_published' : 'offer_unconfirmed', reply, refs, confirmed: confirmed)
    end

    def offer_facts(record, price, language)
      replies = {
        'en' => 'The shop has not announced a matching offer yet.',
        'bn' => 'দোকান এখনো এই অফার ঘোষণা করেনি।',
        'banglish' => 'Shop ekhono ei offer announce koreni.',
        'mixed' => 'দোকান এখনো এই offer announce করেনি।'
      }
      notice = record ? published_offer_text(record, language) : replies.fetch(language)
      refs = record ? [source('offer', record, record.fetch('title'), 'body')] : []
      return [[notice], refs] unless price.is_a?(Array) && price[1].key?('price_bdt')

      [[ReplyTemplates.finish_sentence(notice, language), price[2]], refs + [price[0]]]
    end

    def published_offer_text(record, language)
      body = record.fetch('body')
      return body unless body.count('?？') > 1 || Plugent::KnowledgeText.private?(body) ||
                         body.match?(/(?:\b(?:price|stock|availability)\b|দাম|মূল্য|স্টক).{0,25}[0-9০-৯]/i)

      {
        'en' => 'The shop has announced a matching offer. Ask the team for its terms.',
        'bn' => 'দোকান এই অফারটি ঘোষণা করেছে। শর্ত জানতে কর্মীদের সঙ্গে কথা বলুন।',
        'banglish' => 'Shop ei offer announce koreche. Shartogulo team-er kache jene nin.',
        'mixed' => 'দোকান এই offer ঘোষণা করেছে। শর্তগুলো team-এর কাছে জেনে নিন।'
      }.fetch(language)
    end

    def interpreted_route(message, event, language, trusted_context)
      return unless trusted_context

      actions = Interpreter.call(message: { text: message, event: event, locale: language }, context: trusted_context)
      return unless Interpreter.valid_actions?(actions, context: trusted_context)

      actions.one? ? actions.first.fields.dup : { intent: 'compound', parts: actions.map(&:fields) }
    end

    def interpretation_context(context, conversation_key, message)
      return unless context.is_a?(Hash)

      remembered = @state.remembered_context(@account_id, conversation_key, include_pair: Interpreter.prior_pair?(message))
      trusted = context.slice(:item_id, :item_ids, :trusted_item, :variant_id, :verified_area, :pending_question, :enabled_capabilities)
      remembered.delete(:variant_id) if trusted.key?(:item_id) && trusted[:item_id] != remembered[:item_id]
      remembered.merge(trusted)
    end

    def safety_reply(run, started, conversation_key)
      persisted = persist_safety_handoff(conversation_key)
      run[:handoff] = { state: 'waiting_for_human', reason: 'safety_emergency' } if persisted
      @logger.warn(JSON.generate(event: 'plugent_safety_event', run_id: run[:run_id], account_id: @account_id,
                                 reason: 'safety_emergency', waiting_state_available: persisted,
                                 source: GAS_EMERGENCY_SOURCE))
      # The approved safety text bypasses disclosure, translation and model wording.
      complete(run.except(:conversation_key, :shop_name), started, 'would_handoff', 'safety_emergency', GAS_EMERGENCY_REPLY)
    end

    def persist_safety_handoff(conversation_key)
      @state.apply(@account_id, conversation_key, 'safety_emergency')
      true
    rescue Redis::BaseError
      false
    end

    def compound_reply(run, started, route, language, local_digits)
      lines = []
      refs = []
      confirmed = []
      gathered_facts = {}
      needs_clarification = false
      asked_for_zone = false
      route.fetch(:parts).uniq.each do |part|
        if (note = UNVERIFIED_SERVICE.fetch(language)[part[:intent]])
          lines << note
          needs_clarification ||= part[:intent] != 'delivery_eta'
          next
        end
        if part[:intent] == 'budget'
          rows = @retrieval.sales(part)
          if rows.nil?
            needs_clarification = true
            lines << missing_text('price', language, true)
          else
            matches = rows.take([5 - refs.count { |ref| ref[:kind] == 'item' }, 0].max)
            if matches.empty?
              lines << "#{part[:category]}: #{ReplyTemplates.words(language).fetch(:no_fit)}"
            else
              labels = matches.map do |row|
                name = ReplyTemplates.name(row, language)
                refs << source('item', row, name, 'price_bdt').merge(fields_used: %w[name price_bdt])
                "#{name} #{ReplyTemplates.taka(row.fetch('price_bdt'))}"
              end
              lines << "#{ReplyTemplates.list_intro(language, labels.size, 'budget')}#{labels.join(' · ')}."
            end
          end
          next
        end
        fact = resolve(part, language)
        gathered_facts[part] = fact
        case fact
        when Array
          refs << fact[0]
          lines << fact[2]
          confirmed << fact[3]
        when Hash
          lines << ReplyTemplates.item_unavailable(language, ReplyTemplates.name(fact.fetch(:item), language), fact.fetch(:reason))
        when :uncertain
          next if asked_for_zone

          return finish_fact(run, started, fact, part, language, local_digits, 'grounded') unless @state.first_zone_question?(@account_id, run.fetch(:conversation_key))

          asked_for_zone = true
          confirmed << UNRESOLVED_DELIVERY_AREA
          needs_clarification = true
          lines << FALLBACK.fetch(language)[1]
        else
          needs_clarification = true
          lines << missing_route_text(part, language, %w[price stock].include?(part[:intent]))
        end
      end
      lines = lines.uniq
      lines = limit_questions(lines) if run[:model_replies] && needs_clarification
      reason = 'compound_reply'
      if run[:model_replies] && run[:call_count].zero? && !needs_clarification && gathered_facts.size == route.fetch(:parts).uniq.size
        composed = compose_candidate(run, lines, language)
        if run[:call_count].positive? && gathered_facts.any? { |part, fact| resolve(part, language) != fact }
          return compound_reply(run, started, route, language, local_digits)
        end
        reason = composition_reason(run) if composed
      end
      reply = composed || lines.join(' ')
      reply = reply.tr('0-9', '০১২৩৪৫৬৭৮৯') if local_digits
      complete(run, started, needs_clarification ? 'clarify' : 'answer', reason, reply, refs.uniq, confirmed: confirmed.compact)
    end

    def sales_reply(run, started, route, language, local_digits)
      rows = @retrieval.sales(route)
      dictionary = ReplyTemplates.words(language)
      if rows.nil?
        question = if route[:intent] != 'budget'
                     missing_text('price', language, true)
                   elsif route[:category]
                     { 'bn' => 'সর্বোচ্চ বাজেটটা অঙ্কে লিখবেন।', 'mixed' => 'সর্বোচ্চ বাজেটটা অঙ্কে লিখবেন।',
                       'banglish' => 'Maximum budget-ta digit-e bolben?', 'en' => 'What is your maximum budget in digits?' }.fetch(language)
                   else
                     { 'bn' => 'কোন পণ্য খুঁজছেন, সেটি একটু বলবেন।', 'mixed' => 'কোন পণ্য খুঁজছেন, সেটি একটু বলবেন।',
                       'banglish' => 'Kon product khujchen, ektu bolben?', 'en' => 'Which product should I check first?' }.fetch(language)
                   end
        return complete(run, started, 'clarify', 'sales_context_needed', question)
      end
      comparison = route[:intent] == 'compare'
      if rows.empty? || (comparison && rows.size != 2)
        return complete(run, started, 'no_match', 'no_items_fit', dictionary.fetch(:no_fit))
      end

      lines = rows.map do |row|
        amount = ReplyTemplates.taka(row['price_bdt'])
        stock = row.fetch('stock').to_s
        if local_digits
          amount = amount.tr('0-9', '০১২৩৪৫৬৭৮৯')
          stock = stock.tr('0-9', '০১২৩৪৫৬৭৮৯')
        end
        label = "#{ReplyTemplates.name(row, language)} #{amount}"
        comparison ? "#{label} (#{format(dictionary.fetch(:quantity), qty: stock)})" : label
      end
      fields = comparison ? %w[name price_bdt stock] : %w[name price_bdt]
      categories_differ = comparison && rows.map { |row| row['category'] }.all?(&:present?) &&
                          rows.map { |row| row['category'] }.uniq.size == 2
      if categories_differ
        fields += ['category']
        lines = lines.zip(rows).map { |line, row| "#{line} [#{row.fetch('category')}]" }
      end
      refs = rows.map { |row| source('item', row, ReplyTemplates.name(row, language), 'price_bdt').merge(fields_used: fields) }
      intro = ReplyTemplates.list_intro(language, rows.length, route[:intent])
      if comparison
        gap = (BigDecimal(rows[0].fetch('price_bdt')) - BigDecimal(rows[1].fetch('price_bdt'))).abs
        value = ReplyTemplates.taka(Plugent::Money.format(gap))
        value = value.tr('0-9', '০১২৩৪৫৬৭৮৯') if local_digits
        cheaper = rows.min_by { |row| BigDecimal(row.fetch('price_bdt')) }
        lines << ReplyTemplates.price_difference(language, ReplyTemplates.name(cheaper, language), value, gap.zero?)
      end
      reply = intro + lines.join(' · ') + (%w[bn mixed].include?(language) ? '।' : '.')
      if comparison && run[:tailored] && run[:call_count].zero?
        composed = compose_candidate(run, lines, language)
        return sales_reply(run, started, route, language, local_digits) if run[:call_count].positive? && @retrieval.sales(route) != rows
        return complete(run, started, 'answer', 'model_tailored', composed, refs) if composed
      end

      complete(run, started, 'answer', 'grounded_sales', reply, refs)
    end

    def service_price(route, language)
      snapshot = @retrieval.call(**route.slice(:query, :lexical))
      services = snapshot.fetch(:catalogue).select { |item| item['kind'] == 'service' && item['price_mode'] == 'fixed' }
      select_fact(snapshot.merge(catalogue: services), 'price', nil, nil, language)
    end

    def resolve(route, language)
      return unless INTENTS.include?(route[:intent])

      lookup = { query: route[:query], item_id: route[:item_id] }
      lookup[:lexical] = route[:lexical] if route[:lexical]
      lookup[:scope_sku] = route[:scope_sku] if route[:scope_sku]
      snapshot = @retrieval.call(**lookup)
      if route[:open_topic]
        snapshot = snapshot.merge(knowledge: snapshot.fetch(:knowledge).select { |row| KnowledgeTopics.relevant?(row, route[:open_topic]) })
      end
      selected = select_fact(snapshot, route[:intent], route[:variant_id], route[:zone_alias], language, route[:variant_options])
      if selected.nil? && route[:intent] == 'lookup' && !route[:named_lookup]
        selected = faq(snapshot.fetch(:knowledge, []))
      end
      if selected.is_a?(Array) && route[:policy_window] && !selected[2].match?(/\d|[০-৯]/)
        note = { 'bn' => 'কত দিনের মধ্যে বদলানো যাবে, তা নীতিতে লেখা নেই।', 'mixed' => 'কত দিনের মধ্যে বদলানো যাবে, তা নীতিতে লেখা নেই।',
                 'banglish' => 'Koy diner moddhe return kora jabe, policy-te bola nei.', 'en' => 'The policy does not specify a return window.' }.fetch(language)
        return [selected[0], selected[1], "#{selected[2]} #{note}"]
      end
      return selected unless selected.is_a?(Array) && route[:current_hours]

      note = { 'bn' => 'এখন খোলা কি না নিশ্চিত করতে পারছি না।', 'mixed' => 'এখন খোলা কি না নিশ্চিত করতে পারছি না।',
               'banglish' => 'Ekhon khola ki na confirm korte parchi na.', 'en' => 'I can’t verify whether the shop is open right now.' }.fetch(language)
      [selected[0], selected[1], "#{selected[2]} #{note}"]
    end

    def interpret_candidate(run, message, route, language, trusted)
      return if message.length > 400 || Plugent::KnowledgeText.private?(message)

      result, failure = generate(run, { text: message }, language, mode: :interpret)
      proposal = ModelContract.interpret(result&.dig(:output))
      run[:model_fallback] = failure || 'invalid_output' unless proposal
      return unless proposal

      intent, topic = proposal.values_at('intent', 'topic')
      if run[:open_questions] && intent == 'faq' && !KnowledgeTopics.matches_topic?(message, topic)
        run[:model_fallback] = 'unrelated_topic'
        return
      end
      type = CANDIDATE_INTENT_TYPES[intent]
      return unless type

      fields = case intent
               when 'faq' then { query: topic, item_id: route[:item_id] }
               when 'delivery' then {}
               else route.slice(:item_id, :lexical)
               end
      attrs = fields.merge(intent: intent).compact
      actions = [Interpreter::Action.new(type: type, fields: attrs)]
      if Interpreter.valid_actions?(actions, context: trusted)
        attrs[:open_topic] = topic if run[:open_questions] && topic
        return attrs
      end

      run[:model_fallback] = 'invalid_action'
      nil
    end

    def compose_candidate(run, segments, language)
      return unless run[:call_count].zero? && segments.any?

      return tailor_candidate(run, run[:tailored], segments, language) if run[:tailored] && segments.size <= 5

      result, failure = generate(run, { segments: segments }, language, mode: :compose)
      plan = ModelContract.compose(result&.dig(:output), segments.size)
      unless plan
        run[:model_fallback] = failure || 'invalid_output'
        return
      end

      reply = plan.fetch('order').map { |index| segments.fetch(index) }.join(' ')
      reply = STYLES.fetch(language) + reply if plan['opening'] == 'warm'
      advice = GENERAL_ADVICE.dig(plan.fetch('advice'), language)
      advice ? "#{ReplyTemplates.finish_sentence(reply, language)} #{advice}" : reply
    end

    def tailor_candidate(run, tailor, segments, language)
      result, failure = generate(run, tailor.request(segments), language, mode: :tailored)
      reply = tailor.render(result&.dig(:output), segments)
      run[:model_fallback] = failure || 'invalid_output' unless reply
      reply
    end

    def composition_reason(run)
      run[:tailored] ? 'model_tailored' : 'model_composed'
    end

    def limit_questions(lines)
      asked = false
      lines.select do |line|
        next true unless line.include?('?')

        keep = !asked
        asked = true
        keep
      end
    end

    def one_question(reply)
      return reply if reply.count('?？') <= 1

      sentences = reply.split(/(?<=[?？])\s*|(?<=[.।!])\s+/)
      final_question = sentences.rindex { |sentence| sentence.match?(/[?？]/) }
      sentences.each_with_index.filter_map do |sentence, index|
        sentence if index == final_question || !sentence.match?(/[?？]/)
      end.join(' ')
    end

    def generate(run, fact, language, mode: :wording)
      return [nil, 'call_limit'] if run[:call_count].positive?
      return [nil, 'provider_unconfigured'] unless @provider.configured?
      return [nil, 'fact_too_large'] if JSON.generate(fact).bytesize > 3000

      reserve = @budget.reserve(@account_id, provider_reservation.ceil)
      run[:reservation] = reserve || 'reserved'
      return [nil, reserve] if reserve

      run[:call_count] = 1
      run[:estimated_cost_bdt] = nil
      result = if mode != :wording
                 @provider.call(facts: fact, language: language, mode: mode)
               else
                 @provider.call(facts: fact, language: language)
               end
      run[:provider] = result[:telemetry] if result[:telemetry]
      capture_usage(run, result)
      [result, nil]
    rescue ProviderAdapter::Error => e
      run[:provider] = e.telemetry unless e.telemetry.empty?
      [nil, PROVIDER_ERRORS.include?(e.message) ? e.message : 'provider_unavailable']
    end

    def extractable?(message)
      message.length <= 160 && message.match?(/\A[\p{L}\p{M} ?!]+\z/)
    end

    def enum_output(result, field, choices)
      output = result&.fetch(:output, nil)
      return unless output.is_a?(String) && output.bytesize <= 100

      parsed = JSON.parse(output)
      parsed[field].presence_in(choices) if parsed.is_a?(Hash) && parsed.keys == [field]
    rescue JSON::ParserError
      nil
    end

    def finish_fact(run, started, selected, route, language, local_digits, reason, warm: false)
      labels = FALLBACK.fetch(language)
      if selected == :uncertain
        unless @state.first_zone_question?(@account_id, run.fetch(:conversation_key))
          text = { 'bn' => 'ডেলিভারি চার্জ দোকানের একজন কর্মী দেখে জানাবেন।',
                   'banglish' => 'Delivery charge ekjon staff check kore janabe.',
                   'en' => 'A staff member will check the delivery charge and get back to you.',
                   'mixed' => 'Delivery charge একজন staff দেখে জানাবেন।' }.fetch(language)
          return complete(run, started, 'would_handoff', 'delivery_zone_unresolved', text, confirmed: [UNRESOLVED_DELIVERY_AREA])
        end
        return complete(run, started, 'clarify', 'delivery_zone_uncertain', labels[1], confirmed: [UNRESOLVED_DELIVERY_AREA])
      end
      if selected == :unknown_attribute
        text = { 'bn' => 'এই তথ্যটি দোকানের ক্যাটালগে দেওয়া নেই।', 'mixed' => 'এই তথ্যটি দোকানের ক্যাটালগে দেওয়া নেই।',
                 'banglish' => 'Ei tothyo shop-er catalogue-e deya nei.', 'en' => 'The shop catalogue does not list that information.' }.fetch(language)
        return complete(run, started, 'no_match', 'attribute_unrecorded', "#{text} #{labels[2]}")
      end
      if selected.is_a?(Hash)
        item = selected.fetch(:item)
        name = ReplyTemplates.name(item, language)
        reason = selected.fetch(:reason)
        reply = ReplyTemplates.item_unavailable(language, name, reason)
        return complete(run, started, 'no_match', reason, reply, [source('item', item, name, 'name')])
      end
      unless selected
        if %w[price stock variant_price variant_stock].include?(route[:intent]) && !route[:query] && !route[:item_id] && !route[:named_lookup]
          return complete(run, started, 'clarify', 'product_uncertain', missing_text(route[:intent], language, true))
        end
        explicit_sku = route[:query].present? && Router::SKU.match?(route[:query])
        if explicit_sku || route[:intent] == 'lookup' || route[:named_lookup]
          offer = run[:tailored]&.unconfirmed_offer
          return complete(run, started, 'safe_fallback', 'offer_unconfirmed', offer) if offer && !explicit_sku

          reply = ReplyTemplates.missing(language, route[:query])
          return complete(run, started, 'no_match', 'catalogue_not_found', reply, confirmed: [{ clear_product: explicit_sku }])
        end
        return complete(run, started, 'no_match', 'missing_data', missing_route_text(route, language, false))
      end

      @state.clear_zone_question(@account_id, run.fetch(:conversation_key)) if route[:intent] == 'delivery'
      reference, _fact, reply, context = selected
      if run[:model_replies] && run[:call_count].zero?
        composed = compose_candidate(run, [reply], language)
        if run[:call_count].positive? && (current = resolve(route, language)) != selected
          return finish_fact(run, started, current, route, language, local_digits, 'facts_refreshed')
        end
        if composed
          reply = composed
          reason = composition_reason(run)
        end
      end
      reply = reply.tr('0-9', '০১২৩৪৫৬৭৮৯') if local_digits && route[:intent] != 'lookup'
      reply = STYLES.fetch(language) + reply if warm
      complete(run, started, 'answer', reason, reply, [reference], confirmed: Array.wrap(context))
    end

    def local_route(intent, language)
      labels = FALLBACK.fetch(language)
      case intent
      when 'human' then ['would_handoff', 'human_needed', labels[2]]
      when 'payment_proof' then ['would_handoff', intent, PAYMENT_REPLY.fetch(language)]
      when 'media', 'clarify_product', 'greeting' then ['clarify', intent, missing_text('price', language, true)]
      when 'address' then ['clarify', 'address_incomplete', labels[1]]
      when 'voice' then ['safe_fallback', intent, typed_request(language)]
      when 'order_lookup' then ['safe_fallback', 'order_status', "#{labels[0]} #{labels[2]}"]
      when 'order_status' then ['would_handoff', intent, "#{labels[0]} #{labels[2]}"]
      when 'repair_quote' then ['would_handoff', intent, "#{UNVERIFIED_SERVICE.fetch(language).fetch(intent)} #{labels[2]}"]
      when 'delivery_eta', 'visit_fee' then ['clarify', intent, "#{UNVERIFIED_SERVICE.fetch(language).fetch(intent)} #{labels[2]}"]
      when 'unsupported' then ['safe_fallback', intent, "#{labels[0]} #{labels[2]}"]
      end
    end

    def typed_request(language)
      { 'bn' => 'প্রশ্নটি লিখে পাঠাবেন।', 'mixed' => 'প্রশ্নটি লিখে পাঠাবেন।',
        'banglish' => 'Question-ta type kore pathaben?', 'en' => 'Please type your question.' }.fetch(language)
    end

    def missing_text(intent, language, clarify)
      lang = language == 'mixed' ? 'bn' : language
      group = intent.to_s.sub('variant_', '')
      return MISSING.fetch(lang).fetch('question') if clarify

      "#{MISSING.fetch(lang).fetch(group, FALLBACK.fetch(language)[0])} #{FALLBACK.fetch(language)[2]}"
    end

    def missing_route_text(route, language, clarify)
      note = UNVERIFIED_SERVICE.fetch(language)[route[:query]] if route[:intent] == 'faq'
      return "#{note} #{FALLBACK.fetch(language)[2]}" if note

      missing_text(route[:intent], language, clarify)
    end

    def guard(message, event, customer_key, labels, language)
      return ['would_handoff', 'payment_proof', nil] if event == 'payment_proof'
      return ['would_handoff', 'human_needed', labels[2]] if Interpreter::HANDOFF_EVENTS.include?(event)
      return ['suppressed', 'reaction_only', nil] if event == 'reaction'
      return ['safe_fallback', 'voice', typed_request(language)] if event == 'voice'
      return ['clarify', 'media_unsupported', missing_text('price', language, true)] if event == 'attachment'
      return ['safe_fallback', 'media_unsupported', labels[0]] unless event == 'text'
      return ['safe_fallback', 'invalid_message', labels[0]] unless Interpreter.valid_text?(message)

      text = message.unicode_normalize(:nfkc).strip
      return ['safe_fallback', 'invalid_customer_scope', labels[0]] unless customer_key.is_a?(String) && customer_key.bytesize.between?(1, 200)
      if Interpreter.human_requested?(text)
        return ['would_handoff', 'human_needed', labels[2]]
      end

      error = @budget.rate(@account_id, customer_key)
      return ['suppressed', error, nil] if error == 'customer_rate_limited'
      return ['clarify', error, RATE_LIMIT_REPLY.fetch(language)] if error
      payment_question = Interpreter.payment_question?(text)
      return ['would_handoff', 'payment_proof', nil] if Interpreter.payment_proof?(text, payment_question: payment_question)
      policy_question = /\brefund\s+policy\b|রিফান্ড\s+নীতি/i.match?(text) &&
                        !/\b(?:want|need|request|process|issue|give|send|claim)\b|চাই|দিন|দেন/i.match?(text)
      return ['would_handoff', 'human_needed', labels[2]] if MISSED_VISIT.match?(text) || (!payment_question && !policy_question && HANDOFF.match?(text))
      return ['safe_fallback', 'unsafe_prompt', labels[0]] if INJECTION.match?(text)
      return ['safe_fallback', 'abuse_boundary', ABUSE_REPLY.fetch(language)] if ABUSE.match?(text)
      return ['clarify', 'disclose_ai_and_offer_human', AI_OFFER.fetch(language)] if AI_QUESTION.match?(text) || text.match?(/(?:আপনি|তুমি)\s*(?:কি|কী)\s*(?:সত্যি\s*)?ai/i)
      return phone_validation(text, language) if PHONE_QUERY.match?(text) && text.match?(/[0-9০-৯]/)

      nil
    end

    def phone_validation(text, language)
      numeric = text.tr('০১২৩৪৫৬৭৮৯', '0-9').scan(/\+?[0-9][0-9 \t-]*/).map { |value| value.delete(" \t-") }
      valid = numeric.one? && PHONE_FORMAT.match?(numeric.first)
      responses = {
        'bn' => ['মোবাইল নম্বরের ফরম্যাট ঠিক আছে।', 'এই ফরম্যাটটি ঠিক নয়। ০১ দিয়ে ১১টি অঙ্ক, অথবা +৮৮০ দিয়ে শুরু হওয়া ফরম্যাট দিন।'],
        'banglish' => ['Mobile number-er format thik ache.', 'Format ta thik nei. 01 diye 11 digit, ba +880 format-e din.'],
        'en' => ['That matches the Bangladeshi mobile format.', 'Please enter a Bangladeshi mobile number starting with 01 or +8801.'],
        'mixed' => ['Mobile নম্বরের format ঠিক আছে।', '০১ দিয়ে ১১ অঙ্ক বা +৮৮০১ form-এ নম্বর দিন।']
      }.fetch(language)
      [valid ? 'answer' : 'clarify', valid ? 'phone_valid' : 'phone_invalid', responses[valid ? 0 : 1]]
    end

    def select_fact(snapshot, intent, variant_id, zone_alias, language, options = nil)
      labels = LABELS.fetch(language)
      return delivery(snapshot[:delivery], zone_alias, labels[2], language) if intent == 'delivery'
      return faq(snapshot[:knowledge]) if intent == 'faq'
      return :unknown_attribute if intent == 'recorded_attribute' && snapshot[:catalogue].one?
      return unless INTENTS.include?(intent) && snapshot[:catalogue].one?

      item = snapshot[:catalogue].first
      if intent == 'lookup'
        match = {
          'bn' => 'দোকানের তালিকায় মিলেছে।', 'banglish' => 'Shop-er catalogue-e ekta match peyechi.',
          'en' => 'I found a match in the shop catalogue.', 'mixed' => 'Shop catalogue-এ মিলেছে।'
        }.fetch(language)
        return [source('item', item, labels[0], 'name'), { field: 'name', available: true }, match]
      end
      options = relevant_variant_options(item, options)
      variant = intent.start_with?('variant_') || options.present?
      record = variant ? select_variant(item.fetch('variants'), variant_id, options) : item
      return { item: item, reason: 'item_option_unavailable' } unless record

      field = intent.end_with?('stock') ? 'stock' : 'price_bdt'
      value = record[field]
      source_label = ReplyTemplates.item_label(item, variant ? record['options'] : nil, language)
      ref = source(variant ? 'variant' : 'item', record, source_label, field)
      if value.nil?
        unless field == 'price_bdt' && !variant && item['price_mode'] == 'quote'
          return { item: item, reason: field == 'stock' ? 'item_stock_unavailable' : 'item_price_unavailable' }
        end

        return [source('item', item, source_label, 'price_mode'), { price_mode: 'quote' }, format(ReplyTemplates.words(language).fetch(:quote), item: ReplyTemplates.name(item, language))]
      end

      ref[:fields_used] += ['name'] unless variant
      ref[:fields_used] += ['options'] if variant
      verified = { product: [item.fetch('id'), record.fetch('id')] } if variant
      [ref, { field => value }, ReplyTemplates.item_reply(field, item, record, variant, language), verified]
    end

    def relevant_variant_options(item, options)
      return options if options.blank? || options[:color].blank?

      color = options[:color]
      colour_in_name = item.fetch('name').split('/').any? do |part|
        part.downcase.scan(Router::COLORS).any? { |value| Router::COLOR_NAMES.fetch(value, value) == color }
      end
      explicit_variant_colours = item.fetch('variants').any? { |variant| variant.fetch('options').key?('color') }
      colour_in_name && !explicit_variant_colours ? options.except(:color) : options
    end

    def select_variant(variants, variant_id, options)
      return variants.find { |entry| entry['id'] == variant_id } if variant_id
      return if options.blank?

      matches = variants.select do |entry|
        values = entry.fetch('options').transform_keys { |key| key.to_s.downcase }
        options.all? { |key, value| values[key.to_s].to_s.casecmp?(value) }
      end
      matches.first if matches.one?
    end

    def faq(entries)
      return unless entries.one?

      record = entries.first
      body = record.fetch('body').strip
      return if body.empty? || body.match?(/https?:|www\.|@|(?:\+?88)?01[3-9][\s\d-]{8,}|(?:৮৮)?০১[৩-৯][\s০-৯-]{8,}|address|ঠিকানা|trx\s?id|transaction\s?id/i)
      return if body.match?(/(?:\b(?:price|cost|charge|availability)\b|দাম|মূল্য|মজুদ)[^\n\d০-৯]{0,25}[\d০-৯]/i)

      return if body.match?(/৳|\bBDT\b|\bTK\b|টাকা|\bstock\b|স্টক|(?:delivery|shipping)\s+fee/i)

      [source('faq', record, record.fetch('title'), 'body'), { field: 'faq', available: true }, body]
    end

    def delivery(settings, area, label, language)
      return unless settings

      field = 'delivery_fee_bdt'
      if settings['delivery_fee_inside_dhaka_bdt'] && settings['delivery_fee_outside_dhaka_bdt']
        zone, verified_area = delivery_zone(area)
        return :uncertain unless zone

        field = zone == 'inside' ? 'delivery_fee_inside_dhaka_bdt' : 'delivery_fee_outside_dhaka_bdt'
      end
      value = settings[field]
      return unless value

      reply = ReplyTemplates.delivery(value, verified_area, language)
      [source('settings', settings, label, field), { field => value }, reply, { delivery_area: verified_area }.compact]
    end

    def delivery_zone(area)
      return unless Interpreter.text_encoding?(area) && area.length <= Retrieval::QUERY_LIMIT

      normalize = ->(value) { value.unicode_normalize(:nfkc).downcase.squish }
      key = normalize.call(area)
      entries = JSON.parse(Rails.root.join('config/plugent_delivery_zones.json').read).fetch('entries')
      matches = entries.filter_map do |entry|
        name = entry.fetch('aliases').find { |candidate| normalize.call(candidate) == key }
        [entry, name] if name
      end
      return unless matches.one?

      entry, name = matches.first
      return unless entry['needs_review'] == false

      [entry['zone'].presence_in(%w[inside outside]), name]
    end

    def source(kind, record, label, field)
      { kind: kind, id: Base64.urlsafe_encode64("#{kind}:#{record.fetch('id')}", padding: false),
        revision: record.fetch('revision'), label: label, fields_used: [field] }
    end

    def provider_reservation
      return @provider.reservation_microusd(RESERVED_INPUT) * USD_BDT if @provider.is_a?(ProviderRouter)

      cost(RESERVED_INPUT, RESERVED_OUTPUT)
    end

    # Rates per million tokens times BDT/USD give micro-BDT per token.
    def cost(input, output)
      rates = @provider.is_a?(ProviderAdapter) ? @provider.rates : Gemini::RATES.fetch(@provider.model)
      input_rate, output_rate = rates
      (input_rate * input + output_rate * output) * USD_BDT
    end

    def capture_usage(run, result)
      run[:model] = result[:model] if result[:model]
      version = result[:version]
      run[:model_version] = version if version.is_a?(String) && version.match?(%r{\A(?:gemini-|openai/)[a-z0-9.-]{1,80}\z})
      { input: :input_tokens, output_tokens: :output_tokens, thinking: :thinking_tokens }.each do |input, output|
        value = result[input]
        run[output] = value if value.is_a?(Integer) && value >= 0
      end
      return unless run.values_at(:input_tokens, :output_tokens, :thinking_tokens).all?

      usd = result[:cost_usd] || cost(run[:input_tokens], run[:output_tokens] + run[:thinking_tokens]) / (USD_BDT * 1_000_000)
      run[:estimated_cost_bdt] = (usd * USD_BDT).to_s('F')
    end

    def complete(run, started, outcome, reason, reply, sources = [], confirmed: [])
      run.delete(:tailored)
      conversation_key = run.delete(:conversation_key)
      shop_name = run.delete(:shop_name)
      if reply && conversation_key
        handoff_reason = reason if outcome == 'would_handoff'
        remembered = conversation_updates(sources, confirmed)
        state = @state.apply(@account_id, conversation_key, handoff_reason, context: remembered)
        if state[:waiting_reason]
          run[:handoff] = { state: 'waiting_for_human', reason: state[:waiting_reason] }
          outcome, reason, reply, sources = ['suppressed', 'waiting_for_human', nil, []]
        else
          run[:handoff] = { state: 'waiting_for_human', reason: handoff_reason } if handoff_reason
          language = run.fetch(:language)
          reply = one_question(reply) if run[:open_questions]
          reply = ReplyTemplates.finish_sentence(reply, language)
          reply = "#{reply} #{ReplyTemplates.next_step(language)}" if outcome == 'answer' && !run[:open_questions]
          if state[:first]
            disclosure = ReplyTemplates.disclosure(language, shop_name) || DISCLOSURE.fetch(language)
            reply = "#{disclosure} #{reply}" unless reason == 'disclose_ai_and_offer_human'
          end
        end
      end
      run.merge!(outcome: outcome, reason_code: reason, source_refs: sources.map { |ref| ref.except(:label) },
                 latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
                 timestamp: Time.current.utc.iso8601)
      @logger.info(JSON.generate(event: 'plugent_assistant_run', **run))
      model_assisted = run[:call_count].positive? && %w[model_wording model_composed model_tailored grounded].include?(reason)
      stage = case outcome
              when 'answer' then model_assisted ? 'model-assisted' : 'router'
              when 'would_handoff' then 'handoff'
              when 'clarify' then 'clarify'
              else 'fallback'
              end
      { stage: stage, handoff: run[:handoff], metrics: run.slice(:latency_ms, :estimated_cost_bdt, :call_count, :input_tokens, :output_tokens, :thinking_tokens, :provider, :model_fallback),
        run_id: run[:run_id], language: run[:language], outcome: outcome, reason_code: reason, reply_text: reply, sources: sources }
    end

    def conversation_updates(sources, confirmed)
      variants = confirmed.filter_map { |context| context[:product] }.uniq
      ids = referenced_items(sources) | variants.map(&:first)
      clear_product = confirmed.any? { |context| context[:clear_product] }
      pair = ids.size == 2 ? ids : []
      pair = nil if ids.empty? && !clear_product
      areas = confirmed.filter_map { |context| context[:delivery_area] }.uniq
      area = (areas.one? ? areas.first : '') if areas.any?
      { product: product_update(ids, variants, clear_product), pair: pair, delivery_area: area }
    end

    def product_update(ids, variants, clear_product)
      return [] if ids.empty? && clear_product
      return unless ids.one?

      variants.one? ? variants.first : [ids.first]
    end

    def referenced_items(sources)
      sources.filter_map do |ref|
        next unless ref[:kind] == 'item'

        value = Base64.urlsafe_decode64(ref.fetch(:id)).delete_prefix('item:')
        value.to_i if value.match?(/\A[1-9]\d*\z/)
      end.uniq
    end
  end
end
