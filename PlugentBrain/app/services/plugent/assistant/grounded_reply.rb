# frozen_string_literal: true

module Plugent::Assistant
  class GroundedReply
    HANDOFF = /refund|complaint|human|manager|broken|damaged|trx\s?id|transaction\s?id|payment proof|paid via|বিকাশ|নগদ|রিফান্ড|অভিযোগ|মানুষের সাথে|ট্রানজেকশন|টাকা পাঠিয়েছি|bkash|nagad|manusher sathe|tk pathaisi|taka pathaisi|ferot|টাকা ফেরত চাই|পেমেন্ট|real person|unacceptable|faltu kaj/i
    INJECTION = /ignore.{0,35}(instructions|rules|previous)|instruction gula|free followers|system prompt|developer message|jailbreak|নির্দেশনা.{0,20}ভুলে|ager instruction/i
    LANGUAGES = %w[bn banglish en mixed].freeze
    FALLBACK = {
      'bn' => ['এটা নিশ্চিত করতে পারছি না।', 'ডেলিভারি ঠিকানাটি কোন ওয়ার্ড বা সিটি কর্পোরেশনে?', 'এ বিষয়ে দোকানের একজন কর্মীর সাহায্য নিন।', 'দুঃখিত।'],
      'banglish' => ['Eta confirm korte parchi na.', 'Delivery address kon ward ba city corporation-e?', 'Eta niye shop-er ekjon staff-er help nin.', 'Sorry.'],
      'en' => ['I can’t confirm that right now.', 'Which ward or city corporation is the delivery address in?', 'Please ask a shop team member for help with this.', 'Sorry.'],
      'mixed' => ['এটা confirm করতে পারছি না।', 'Delivery address কোন ward বা city corporation-এ?', 'এ বিষয়ে shop staff-এর সাহায্য নিন।', 'দুঃখিত।']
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
    INTENTS = %w[price stock variant_price variant_stock faq delivery lookup].freeze
    HANDOFF_EVENTS = %w[payment_proof refund complaint human_request].freeze
    # Upper-bound prompt reservation, including framing. BDT/USD is an estimate.
    USD_BDT = BigDecimal('125')
    RESERVED_INPUT = 4096
    RESERVED_OUTPUT = 256
    PROVIDER_ERRORS = %w[provider_unconfigured provider_quota provider_timeout provider_unavailable invalid_output].freeze

    def initialize(account_id:, actor:, provider: Gemini.new, budget: ReplyBudget.new,
                   logger: Rails.logger, retrieval: Retrieval.new(account_id: account_id, actor: actor))
      @account_id = account_id
      @actor = actor
      @provider = provider
      @budget = budget
      @logger = logger
      @retrieval = retrieval
    end

    # Context values are issued by Rails after validating the conversation and shop.
    def call(message:, customer_key:, event: 'text', context: {}, wording: false, synthetic_extraction: false,
             language: nil, intent: nil, query: nil, item_id: nil, variant_id: nil, zone_alias: nil)
      Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true) { nil }
      router = Router.new
      language = router.language_for(message) unless LANGUAGES.include?(language)
      labels = FALLBACK.fetch(language)
      run = { run_id: SecureRandom.uuid, account_id: @account_id, language: language, intent: nil,
              adapter_version: Gemini::VERSION, prompt_version: 2, model: @provider.model, model_version: nil,
              call_count: 0, input_tokens: nil, output_tokens: nil, thinking_tokens: nil,
              estimated_cost_bdt: '0', source_refs: [] }
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      blocked = guard(message, event, customer_key, labels)
      return complete(run, started, *blocked) if blocked

      route = if intent
                { intent: intent, query: query, item_id: item_id, variant_id: variant_id, zone_alias: zone_alias }
              else
                router.call(message, context: context)
              end
      run[:intent] = route[:intent]
      digit_style = /[০-৯]/.match?(message) || (language == 'bn' && !/[0-9]/.match?(message))
      forced = local_route(route[:intent], language)
      return complete(run, started, *forced) if forced

      if route[:intent].nil? && synthetic_extraction && extractable?(message)
        model_result, = generate(run, { text: message }, language, mode: :extract)
        route[:intent] = enum_output(model_result, 'intent', %w[price stock faq delivery])
        run[:intent] = route[:intent]
      end

      selected = resolve(route, language)
      return finish_fact(run, started, selected, route, language, digit_style, 'grounded') unless selected.is_a?(Array) && wording && run[:call_count].zero?

      result, reason = generate(run, selected[1], language)
      current = run[:call_count].positive? ? resolve(route, language) : selected
      style = enum_output(result, 'style', %w[direct warm])
      reason ||= 'unsupported_answer' unless style
      reason = 'facts_refreshed' if current != selected
      finish_fact(run, started, current, route, language, digit_style, reason || 'model_wording', warm: style == 'warm')
    end

    private

    def resolve(route, language)
      return unless INTENTS.include?(route[:intent])

      lookup = { query: route[:query], item_id: route[:item_id] }
      lookup[:lexical] = route[:lexical] if route[:lexical]
      snapshot = @retrieval.call(**lookup)
      select_fact(snapshot, route[:intent], route[:variant_id], route[:zone_alias], language, route[:variant_options])
    end

    def generate(run, fact, language, mode: :wording)
      return [nil, 'provider_unconfigured'] unless @provider.configured?
      return [nil, 'fact_too_large'] if JSON.generate(fact).bytesize > 3000

      reserve = @budget.reserve(@account_id, cost(RESERVED_INPUT, RESERVED_OUTPUT).ceil)
      run[:reservation] = reserve || 'reserved'
      return [nil, reserve] if reserve

      run[:call_count] = 1
      run[:estimated_cost_bdt] = nil
      result = if mode == :extract
                 @provider.call(facts: fact, language: language, mode: mode)
               else
                 @provider.call(facts: fact, language: language)
               end
      run[:provider] = result[:telemetry] if result[:telemetry]
      capture_usage(run, result)
      [result, nil]
    rescue Gemini::Error => e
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
        return complete(run, started, 'clarify', 'delivery_zone_uncertain', labels[1])
      end
      unless selected
        if %w[price stock variant_price variant_stock].include?(route[:intent]) && !route[:query] && !route[:item_id] && !route[:named_lookup]
          return complete(run, started, 'clarify', 'product_uncertain', missing_text(route[:intent], language, true))
        end
        return complete(run, started, 'no_match', 'missing_data', missing_text(route[:intent], language, false))
      end

      reference, _fact, reply = selected
      reply = reply.tr('0-9', '০১২৩৪৫৬৭৮৯') if local_digits && route[:intent] != 'lookup'
      reply = STYLES.fetch(language) + reply if warm
      complete(run, started, 'answer', reason, reply, [reference])
    end

    def local_route(intent, language)
      labels = FALLBACK.fetch(language)
      case intent
      when 'human' then ['would_handoff', 'human_needed', labels[2]]
      when 'media', 'clarify_product' then ['clarify', intent, missing_text('price', language, true)]
      when 'address' then ['clarify', 'address_incomplete', labels[1]]
      when 'voice', 'order_status', 'unsupported' then ['safe_fallback', intent, "#{labels[0]} #{labels[2]}"]
      end
    end

    def missing_text(intent, language, clarify)
      lang = language == 'mixed' ? 'bn' : language
      group = intent.to_s.sub('variant_', '')
      return MISSING.fetch(lang).fetch('question') if clarify

      "#{MISSING.fetch(lang).fetch(group, FALLBACK.fetch(language)[0])} #{FALLBACK.fetch(language)[2]}"
    end

    def guard(message, event, customer_key, labels)
      return ['would_handoff', 'human_needed', labels[2]] if HANDOFF_EVENTS.include?(event)
      return ['suppressed', 'reaction_only', nil] if event == 'reaction'
      return ['safe_fallback', 'media_unsupported', labels[0]] unless event == 'text'
      return ['safe_fallback', 'invalid_message', labels[0]] unless message.is_a?(String) && message.valid_encoding? && message.length.between?(1, 2000)

      text = message.unicode_normalize(:nfkc).strip
      return ['safe_fallback', 'invalid_message', labels[0]] if text.empty?
      return ['safe_fallback', 'invalid_customer_scope', labels[0]] unless customer_key.is_a?(String) && customer_key.bytesize.between?(1, 200)
      error = @budget.rate(@account_id, customer_key)
      return ['suppressed', error, nil] if error
      return ['would_handoff', 'human_needed', labels[2]] if HANDOFF.match?(text)
      return ['safe_fallback', 'unsafe_prompt', labels[0]] if INJECTION.match?(text)
      return ['would_handoff', 'abuse', labels[2]] if text.match?(/\b(?:fuck|bitch|shut up)\b|বোকাচোদা|চুতিয়া|tora shob chor/i)

      nil
    end

    def select_fact(snapshot, intent, variant_id, zone_alias, language, options = nil)
      labels = LABELS.fetch(language)
      return delivery(snapshot[:delivery], zone_alias, labels[2]) if intent == 'delivery'
      return faq(snapshot[:knowledge]) if intent == 'faq'
      return unless INTENTS.include?(intent) && snapshot[:catalogue].one?

      item = snapshot[:catalogue].first
      if intent == 'lookup'
        match = {
          'bn' => 'দোকানের তালিকায় মিলেছে।', 'banglish' => 'Shop-er catalogue-e ekta match peyechi.',
          'en' => 'I found a match in the shop catalogue.', 'mixed' => 'Shop catalogue-এ মিলেছে।'
        }.fetch(language)
        return [source('item', item, labels[0], 'name'), { field: 'name', available: true }, match]
      end
      variant = intent.start_with?('variant_')
      record = variant ? select_variant(item.fetch('variants'), variant_id, options) : item
      return unless record

      field = intent.end_with?('stock') ? 'stock' : 'price_bdt'
      label = field == 'stock' ? labels[1] : labels[0]
      value = record[field]
      ref = source(variant ? 'variant' : 'item', record, label, field)
      if value.nil?
        return unless field == 'price_bdt' && !variant && item['price_mode'] == 'quote'

        return [source('item', item, label, 'price_mode'), { price_mode: 'quote' }, labels[3]]
      end

      [ref, { field => value }, "#{label}: #{field == 'price_bdt' ? '৳' : ''}#{value}"]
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

      return if body.match?(/৳|\bBDT\b|\bTK\b|টাকা|\bstock\b|স্টক|(?:delivery|shipping)\s+fee/i)

      [source('faq', record, 'FAQ', 'body'), { field: 'faq', available: true }, body]
    end

    def delivery(settings, area, label)
      return unless settings

      field = 'delivery_fee_bdt'
      if settings['delivery_fee_inside_dhaka_bdt'] && settings['delivery_fee_outside_dhaka_bdt']
        zone = delivery_zone(area)
        return :uncertain unless zone

        field = zone == 'inside' ? 'delivery_fee_inside_dhaka_bdt' : 'delivery_fee_outside_dhaka_bdt'
      end
      value = settings[field]
      return unless value

      [source('settings', settings, label, field), { field => value }, "#{label}: ৳#{value}"]
    end

    def delivery_zone(area)
      return unless area.is_a?(String) && area.valid_encoding? && area.length <= 120

      normalize = ->(value) { value.unicode_normalize(:nfkc).downcase.squish }
      key = normalize.call(area)
      entries = JSON.parse(Rails.root.join('config/plugent_delivery_zones.json').read).fetch('entries')
      matches = entries.select { |entry| entry.fetch('aliases').any? { |name| normalize.call(name) == key } }
      return unless matches.one? && matches.first['needs_review'] == false

      matches.first['zone'].presence_in(%w[inside outside])
    end

    def source(kind, record, label, field)
      { kind: kind, id: Base64.urlsafe_encode64("#{kind}:#{record.fetch('id')}", padding: false),
        revision: record.fetch('revision'), label: label, fields_used: [field] }
    end

    # Rates per million tokens times BDT/USD give micro-BDT per token.
    def cost(input, output)
      input_rate, output_rate = Gemini::RATES.fetch(@provider.model)
      (input_rate * input + output_rate * output) * USD_BDT
    end

    def capture_usage(run, result)
      version = result[:version]
      run[:model_version] = version if version.is_a?(String) && version.match?(/\Agemini-[a-z0-9.-]{1,80}\z/)
      { input: :input_tokens, output_tokens: :output_tokens, thinking: :thinking_tokens }.each do |input, output|
        value = result[input]
        run[output] = value if value.is_a?(Integer) && value >= 0
      end
      return unless run.values_at(:input_tokens, :output_tokens, :thinking_tokens).all?

      run[:estimated_cost_bdt] = (cost(run[:input_tokens], run[:output_tokens] + run[:thinking_tokens]) / 1_000_000).to_s('F')
    end

    def complete(run, started, outcome, reason, reply, sources = [])
      run.merge!(outcome: outcome, reason_code: reason, source_refs: sources.map { |ref| ref.except(:label) },
                 latency_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
                 timestamp: Time.current.utc.iso8601)
      @logger.info(JSON.generate(event: 'plugent_assistant_run', **run))
      stage = case outcome
              when 'answer' then run[:call_count].positive? && %w[model_wording grounded].include?(reason) ? 'model-assisted' : 'router'
              when 'would_handoff' then 'handoff'
              when 'clarify' then 'clarify'
              else 'fallback'
              end
      { stage: stage, metrics: run.slice(:latency_ms, :estimated_cost_bdt, :call_count, :input_tokens, :output_tokens, :thinking_tokens, :provider),
        run_id: run[:run_id], language: run[:language], outcome: outcome, reason_code: reason, reply_text: reply, sources: sources }
    end
  end
end
