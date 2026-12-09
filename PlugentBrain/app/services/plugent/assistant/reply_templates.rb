# frozen_string_literal: true

module Plugent::Assistant
  module ReplyTemplates
    module_function

    WORDS = {
      'bn' => { size: 'সাইজ', color: 'রং', stock: '%{item} এখন %{qty}টা আছে।', zero: '%{item} এখন স্টকে নেই।',
                quote: '%{item} এর দাম জানতে দোকানে যোগাযোগ করুন।', fee: '%{area}ডেলিভারি চার্জ %{price}।',
                area: '%{name} এলাকায় ', missing: '%{code}আমাদের ক্যাটালগে পাওয়া যায়নি। পণ্যের নাম বা ছবি পাঠাবেন?',
                code: '%{sku} কোডটি ', no_fit: 'এই শর্তে ক্যাটালগে কোনো পণ্য মেলেনি।',
                matches: 'এই পণ্যগুলো দেখতে পারেন: ', compare: 'দুটির বর্তমান দাম ও স্টক: ', quantity: 'স্টকে %{qty}টা' },
      'banglish' => { size: 'size', color: 'color', stock: '%{item}-e ekhon %{qty} ta ache.', zero: '%{item} ekhon stock-e nei.',
                      quote: '%{item} er dam jante shop-e jogajog korun.', fee: '%{area}delivery charge %{price}.',
                      area: '%{name} te ', missing: '%{code}amader catalogue-e pai nai. Product-er naam ba photo pathan.',
                      code: '%{sku} code ta ', no_fit: 'Ei condition-e catalogue-e kono product paini.',
                      matches: 'Ei option-gulo dekhte paren: ', compare: 'Ei duto option-er daam ar stock: ', quantity: 'stock-e %{qty} ta' },
      'en' => { size: 'size', color: 'colour', stock: '%{item}: %{qty} available.', zero: '%{item} is out of stock.',
                quote: 'Ask the shop for a quote for %{item}.', fee: 'Delivery %{area}costs %{price}.',
                area: 'to %{name} ', missing: '%{code}I couldn’t find a match in our catalogue. Please send the product name or a photo.',
                code: 'I checked the code %{sku}. ', no_fit: 'No products in our catalogue match those conditions.',
                matches: 'Here are the available options: ', compare: 'Current prices and stock: ', quantity: '%{qty} in stock' }
    }.freeze

    def words(language)
      WORDS.fetch(language == 'mixed' ? 'bn' : language)
    end

    def name(item, language)
      aliases = item.fetch('name').split('/').map(&:strip)
      return aliases.find { |part| part.match?(/[\u0980-\u09ff]/) } || aliases.first if %w[bn mixed].include?(language)

      aliases.find { |part| !part.match?(/[\u0980-\u09ff]/) } || aliases.first
    end

    def item_label(item, options, language)
      options = options || {}
      dictionary = words(language)
      attributes = options.map { |key, value| "#{key == 'size' ? value : dictionary.fetch(key.to_sym, key)} #{key == 'size' ? dictionary[:size] : value}" }
      if %w[banglish en].include?(language) && options['color']
        colour = options.fetch('color')
        attributes = [colour, *attributes.reject { |value| value.start_with?("#{dictionary.fetch(:color)} ") }]
      end
      ([name(item, language)] + attributes).join(' ')
    end

    def taka(value)
      "৳#{value.to_s.delete_suffix('.00')}"
    end

    def item_reply(field, item, record, variant, language)
      dictionary = words(language)
      label = item_label(item, variant ? record['options'] : nil, language)
      return "#{label} #{taka(record[field])}#{language == 'bn' || language == 'mixed' ? '।' : '.'}" if field == 'price_bdt'

      quantity = record.fetch(field)
      format(dictionary.fetch(quantity.zero? ? :zero : :stock), item: label, qty: quantity)
    end

    def delivery(value, area, language)
      dictionary = words(language)
      area = area.to_s.gsub(/\b(?:DNCC|DSCC|City Corporation|city)\b|ঢাকা উত্তর|ঢাকা দক্ষিণ|সিটি কর্পোরেশন/i, '').squish
      context = area.present? ? format(dictionary.fetch(:area), name: area) : ''
      reply = format(dictionary.fetch(:fee), area: context, price: taka(value))
      reply.sub(/\A[a-z]/) { |char| char.upcase }
    end

    def list_intro(language, count, intent)
      return words(language).fetch(:compare) if intent == 'compare'

      if intent == 'category_search'
        return { 'bn' => 'কাছাকাছি পাওয়া যায়: ', 'mixed' => 'কাছাকাছি পাওয়া যায়: ',
                 'banglish' => 'Kachakachi paben: ', 'en' => 'Closest available: ' }.fetch(language)
      end
      return words(language).fetch(:matches) if count > 1

      { 'bn' => 'এই পণ্যটি দেখতে পারেন: ', 'mixed' => 'এই পণ্যটি দেখতে পারেন: ',
        'banglish' => 'Ei option-ta dekhte paren: ', 'en' => 'Here is an available option: ' }.fetch(language)
    end

    def price_difference(language, cheaper, amount, equal)
      return { 'bn' => 'দুটির দাম সমান', 'mixed' => 'দুটির দাম সমান',
               'banglish' => 'Duitor daam shoman', 'en' => 'Both cost the same' }.fetch(language) if equal

      case language
      when 'banglish' then "#{cheaper} #{amount} kom"
      when 'en' then "#{cheaper} costs #{amount} less"
      else "#{cheaper} #{amount} কম"
      end
    end

    def item_unavailable(language, item, reason)
      lang = language == 'mixed' ? 'bn' : language
      detail = {
        'item_option_unavailable' => ['এই সাইজ বা রঙটির তথ্য তালিকায় নেই', 'Ei size ba color-er info catalogue-e nei', 'The requested size or colour is not listed'],
        'item_stock_unavailable' => ['বর্তমান স্টকের সংখ্যা দেওয়া নেই', 'Ekhonkar stock-er shonkha deya nei', 'The current stock count is not listed'],
        'item_price_unavailable' => ['এই বিকল্পের দাম দেওয়া নেই', 'Ei option-er dam deya nei', 'The price for this option is not listed']
      }.fetch(reason).fetch(%w[bn banglish en].index(lang))
      "#{item} — #{detail}#{lang == 'bn' ? '।' : '.'}"
    end

    def disclosure(language, shop_name)
      name = shop_name.to_s.squish
      return if name.blank?

      { 'bn' => "আমি #{name}-এর এআই সহকারী।",
        'mixed' => "আমি #{name}-এর এআই সহকারী।",
        'banglish' => "Ami #{name}-er AI assistant.",
        'en' => "I’m the AI assistant for #{name}." }.fetch(language)
    end

    def next_step(language)
      { 'bn' => 'আর কিছু জানতে চাইলে বলুন।', 'mixed' => 'আর কিছু জানতে চাইলে বলুন।',
        'banglish' => 'Aro kichu jante chaile bolben.', 'en' => 'Ask me if you’d like another detail.' }.fetch(language)
    end

    def finish_sentence(text, language)
      return text unless %w[bn mixed].include?(language)

      text.sub(/[.?!।]?\z/, '।')
    end

    def missing(language, sku)
      dictionary = words(language)
      code = sku.present? ? format(dictionary.fetch(:code), sku: sku.upcase) : ''
      reply = format(dictionary.fetch(:missing), code: code)
      reply.sub(/\A[a-z]/) { |char| char.upcase }
    end
  end
end
