# frozen_string_literal: true

module Plugent::Assistant
  class PhotoMatches
    MIN_SIMILARITY = 0.77
    CORROBORATED_MIN_SIMILARITY = 0.67
    CLOSE_GAP = 0.04
    MAX_CARDS = 3

    REPLIES = {
      'bn' => ['ছবির সঙ্গে মিল আছে। কোন পণ্যটি খুঁজছেন?',
               'নিশ্চিত মিল পাইনি। ছবির কোন পণ্যটি খুঁজছেন? নাম, কোড বা কাছ থেকে তোলা ছবি পাঠান।'],
      'banglish' => ['Chobir sathe mil ache. Kon product ta khujchen?',
                     'Nishchit mil pai nai. Chobir kon product ta khujchen? Naam, SKU ba close-up pathan.'],
      'mixed' => ['ছবির সঙ্গে মিল আছে। কোন product খুঁজছেন?',
                  'নিশ্চিত মিল পাইনি। ছবির কোন product খুঁজছেন? নাম, SKU বা কাছের ছবি পাঠান।'],
      'en' => ['I found possible matches. Which item do you mean?',
               'I couldn’t find a reliable match. Which item in the photo do you mean? Send its name, SKU, or a closer photo.']
    }.freeze
    LIMIT_REPLIES = {
      'bn' => 'এখন আর ছবি খোঁজা যাচ্ছে না। পণ্যের নাম বা কোড লিখুন।',
      'banglish' => 'Ekhon ar chobi diye khoja jacche na. Product-er naam ba SKU likhun.',
      'mixed' => 'এখন ছবি খোঁজা যাচ্ছে না। Product-এর নাম বা SKU লিখুন।',
      'en' => 'Photo search is unavailable right now. Enter the product name or SKU.'
    }.freeze
    DAILY_LIMIT_REPLIES = {
      'bn' => 'আজকের ছবি দিয়ে খোঁজার সীমা শেষ। পণ্যের নাম বা কোড লিখে জানতে পারেন।',
      'banglish' => 'Ajker photo search-er limit shesh. Product-er naam ba SKU likhe jiggesh korun.',
      'mixed' => 'আজকের photo search-এর সীমা শেষ। পণ্যের নাম বা SKU লিখুন।',
      'en' => 'Today’s photo search limit has been reached. You can still ask by product name or SKU.'
    }.freeze

    def initialize(account_id:, actor:, encoder: PhotoEncoder.new, budget: ReplyBudget.new)
      @account_id = account_id
      @actor = actor
      @encoder = encoder
      @budget = budget
    end

    def call(bytes, language:, text:)
      labels = REPLIES.fetch(language, REPLIES.fetch('en'))
      caption = Router.new.normalize(text.to_s).gsub(Router::SKU, ' ')
      requested_colour = PhotoColourHint.from_caption(caption)
      size = caption.match(Router::VARIANT)&.captures&.compact&.first
      cards = direct_cards(text, requested_colour, size)
      if cards.empty?
        limit = @budget.reserve_photo(@account_id)
        if limit
          labels_for_limit = limit == 'shop_quota_exceeded' ? DAILY_LIMIT_REPLIES : LIMIT_REPLIES
          return { outcome: 'clarify', reason_code: limit, reply_text: labels_for_limit.fetch(language, labels_for_limit.fetch('en')),
                   sources: [], cards: [] }
        end

        query_hue = PhotoWarmHue.measure(bytes) unless requested_colour
        cards = query_cards(bytes, requested_colour, query_hue, size)
      end
      { outcome: cards.empty? ? 'clarify' : 'answer', reason_code: cards.empty? ? 'photo_no_match' : 'photo_candidates',
        language: language, reply_text: labels.fetch(cards.empty? ? 1 : 0), cards: cards, sources: cards.map { |entry| entry.fetch(:source) } }
    rescue PhotoEncoder::Unavailable
      { outcome: 'clarify', reason_code: 'photo_encoder_unavailable', language: language, reply_text: labels.fetch(1), cards: [], sources: [] }
    end

    def refresh(turn)
      return turn unless turn[:cards].present?

      cards = in_shop do
        turn.fetch(:cards).filter_map do |candidate|
          item = eligible_items.find_by(id: candidate.fetch(:id))
          image_id = candidate.dig(:source, :reference_id)
          next unless item && (!image_id || valid_reference?(item, image_id))

          card(item, image_id, candidate[:requested_colour]&.to_sym, candidate[:requested_size])
        end
      end
      return turn.merge(cards: cards, sources: cards.map { |entry| entry.fetch(:source) }) unless cards.empty?

      turn.merge(cards: [], sources: [], outcome: 'clarify', reason_code: 'photo_no_match',
                 reply_text: REPLIES.fetch(turn[:language], REPLIES.fetch('en')).last)
    end

    private

    def query_cards(bytes, requested_colour, query_hue, size)
      vectors = @encoder.query(bytes)
      cards = ranked_cards(vectors, requested_colour, query_hue, size)
      return cards if cards.any? || vectors.empty?

      ranked_cards(@encoder.query(bytes, balanced: true), requested_colour, query_hue, size)
    end

    def direct_cards(text, requested_colour, size)
      normalized = Router.new.normalize(text.to_s)
      codes = normalized.scan(Router::SKU).uniq
      return [] if normalized.blank? || codes.size > 1

      in_shop do
        item = eligible_items.find_by(normalized_sku: codes.first || normalized)
        item ? [card(item, nil, requested_colour, size)].compact : []
      end
    end

    def ranked_cards(vectors, requested_colour, query_hue, size)
      return [] if vectors.empty?

      in_shop do
        scope = Plugent::CatalogueImage.where(account_id: @account_id, catalogue_item_id: eligible_items.select(:id),
                                              photo_embedding_version: PhotoEncoder::VERSION)
        candidates = vectors.flat_map { |vector| nearest_references(scope, vector) }
                            .sort_by { |image_id, item_id, distance| [distance, item_id, image_id] }
        records = eligible_items.where(id: candidates.map(&:second)).index_by(&:id)
        eligible_cards(candidates, records, requested_colour, scope, query_hue, size)
      end
    end

    def nearest_references(scope, vector)
      query = scope.nearest_neighbors(:photo_embedding, vector, distance: 'cosine').limit(4 * MAX_CARDS)
      query.reselect(:id, :catalogue_item_id, query.select_values.last).map do |row|
        [row.id, row.catalogue_item_id, row.neighbor_distance.to_f]
      end
    end

    def eligible_cards(candidates, records, requested_colour, scope, query_hue, size)
      cards = {}
      candidates.each do |image_id, item_id, distance|
        item = records[item_id]
        next if cards.key?(item_id) || !item || !acceptable?(item, requested_colour, 1 - distance)
        next if !cards.empty? && distance - cards.values.first.last > CLOSE_GAP
        next unless consistent_reference?(scope, image_id, query_hue)

        candidate = card(item, image_id, requested_colour, size)
        cards[item_id] = [candidate, distance] if candidate
        break if cards.size >= MAX_CARDS
      end
      cards.values.map(&:first)
    end

    def consistent_reference?(scope, image_id, query_hue)
      return true unless query_hue

      bytes = scope.where(id: image_id).pick(:bytes)
      bytes && !PhotoWarmHue.conflict?(query_hue, PhotoWarmHue.measure(bytes))
    end

    def acceptable?(item, requested_colour, similarity)
      recorded = PhotoColourHint.from_catalogue(item.custom_fields['colour']) if requested_colour
      threshold = recorded && recorded == requested_colour ? CORROBORATED_MIN_SIMILARITY : MIN_SIMILARITY
      similarity >= threshold
    end

    def eligible_items
      scope = Plugent::CatalogueItem.where(account_id: @account_id, status: 'visible', kind: 'product')
      scope.where(stock: nil).or(scope.where(stock: 1..))
    end

    def valid_reference?(item, image_id)
      Plugent::CatalogueImage.exists?(account_id: @account_id, catalogue_item_id: item.id, id: image_id,
                                     photo_embedding_version: PhotoEncoder::VERSION)
    end

    def card(item, image_id, requested_colour, size)
      recorded = PhotoColourHint.from_catalogue(item.custom_fields['colour']) if requested_colour
      if size || (requested_colour && recorded != requested_colour)
        variant = eligible_variant(item, size, requested_colour, recorded)
      end
      return if variant == :unavailable

      price = variant ? variant.price_bdt : item.price_bdt
      stock = variant ? variant.stock : item.stock
      fields = %w[name sku price_bdt stock]
      fields << 'reference_photo' if image_id
      source = { kind: 'photo_candidate', id: Base64.urlsafe_encode64("item:#{item.id}"), label: item.name,
                 revision: item.revision, fields_used: fields, reference_id: image_id }
      source.merge!(variant_id: variant.id, variant_revision: variant.revision) if variant
      { id: item.id, name: item.name, sku: item.sku, price_bdt: price && Plugent::Money.format(price), stock: stock, source: source,
        requested_colour: requested_colour&.to_s, requested_size: size }
    end

    def eligible_variant(item, size, colour, product_colour)
      variants = Plugent::CatalogueVariant.where(account_id: @account_id, catalogue_item_id: item.id).order(:id).limit(51).to_a
      return :unavailable if variants.size > 50

      matches = variants.select do |variant|
        options = variant.options
        variant_colour = PhotoColourHint.from_catalogue(options['color'] || options['colour'])
        (!size || options['size'].to_s.casecmp?(size)) && (!colour || colour == (variant_colour || product_colour))
      end
      return :unavailable unless matches.one? && matches.first.stock != 0

      matches.first
    end

    def in_shop(&)
      Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true, &)
    end
  end
end
