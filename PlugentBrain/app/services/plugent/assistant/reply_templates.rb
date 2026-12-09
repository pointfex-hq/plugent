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
      if language == 'banglish' && options['color']
        attributes = [options.fetch('color'), *attributes.reject { |value| value.start_with?('color ') }]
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

    def missing(language, sku)
      dictionary = words(language)
      code = sku.present? ? format(dictionary.fetch(:code), sku: sku.upcase) : ''
      reply = format(dictionary.fetch(:missing), code: code)
      reply.sub(/\A[a-z]/) { |char| char.upcase }
    end
  end
end
