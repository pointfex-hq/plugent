# frozen_string_literal: true

module Plugent::Assistant
  class PhotoMatches
    MIN_SIMILARITY = 0.80
    CLOSE_GAP = 0.04
    MAX_CARDS = 3

    REPLIES = {
      'bn' => ['ছবির সঙ্গে মিল আছে। কোন পণ্যটি খুঁজছেন?', 'নিশ্চিত মিল পাইনি। পরিষ্কার ছবি, নাম বা পণ্য কোড পাঠান।'],
      'banglish' => ['Chobir sathe mil ache. Kon product ta khujchen?', 'Nishchit mil pai nai. Clear chobi, naam ba SKU pathan.'],
      'mixed' => ['ছবির সঙ্গে মিল আছে। কোন product খুঁজছেন?', 'নিশ্চিত মিল পাইনি। পরিষ্কার ছবি, নাম বা SKU পাঠান।'],
      'en' => ['I found possible matches. Which item do you mean?', 'I couldn’t find a reliable match. Send a clearer photo, name, or SKU.']
    }.freeze
    LIMIT_REPLIES = {
      'bn' => 'এখন আর ছবি খোঁজা যাচ্ছে না। পণ্যের নাম বা কোড লিখুন।',
      'banglish' => 'Ekhon ar chobi diye khoja jacche na. Product-er naam ba SKU likhun.',
      'mixed' => 'এখন ছবি খোঁজা যাচ্ছে না। Product-এর নাম বা SKU লিখুন।',
      'en' => 'Photo search is unavailable right now. Enter the product name or SKU.'
    }.freeze

    def initialize(account_id:, actor:, encoder: PhotoEncoder.new, budget: ReplyBudget.new)
      @account_id = account_id
      @actor = actor
      @encoder = encoder
      @budget = budget
    end

    def call(bytes, language:, text:)
      labels = REPLIES.fetch(language, REPLIES.fetch('en'))
      cards = direct_cards(text)
      if cards.empty?
        limit = @budget.reserve_photo(@account_id)
        if limit
          return { outcome: 'clarify', reason_code: limit, reply_text: LIMIT_REPLIES.fetch(language, LIMIT_REPLIES.fetch('en')),
                   sources: [], cards: [] }
        end

        cards = ranked_cards(@encoder.call(bytes))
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

          card(item, image_id)
        end
      end
      return turn.merge(cards: cards, sources: cards.map { |entry| entry.fetch(:source) }) unless cards.empty?

      turn.merge(cards: [], sources: [], outcome: 'clarify', reason_code: 'photo_no_match',
                 reply_text: REPLIES.fetch(turn[:language], REPLIES.fetch('en')).last)
    end

    private

    def direct_cards(text)
      in_shop do
        item = eligible_items.find_by(normalized_sku: text.unicode_normalize(:nfkc).downcase) if text.present?
        item ? [card(item, nil)] : []
      end
    end

    def ranked_cards(vector)
      in_shop do
        ids = eligible_items.select(:id)
        candidates = Plugent::CatalogueImage.where(account_id: @account_id, catalogue_item_id: ids, photo_embedding_version: PhotoEncoder::VERSION)
                                           .nearest_neighbors(:photo_embedding, vector, distance: 'cosine').limit(4 * MAX_CARDS)
        distance = candidates.select_values.last
        candidates = candidates.reselect(:id, :catalogue_item_id, distance).map { |row| [row.id, row.catalogue_item_id, row.neighbor_distance.to_f] }
        eligible_cards(candidates)
      end
    end

    def eligible_cards(candidates)
      ranked = candidates.uniq { |(_, item_id, _)| item_id }.select { |(_, _, distance)| 1 - distance >= MIN_SIMILARITY }
      return [] if ranked.empty?

      best = ranked.first.last
      shortlist = ranked.take_while { |(_, _, distance)| distance - best <= CLOSE_GAP }.first(MAX_CARDS)
      records = eligible_items.where(id: shortlist.map(&:second)).index_by(&:id)
      shortlist.filter_map { |image_id, item_id, _| card(records[item_id], image_id) if records[item_id] }
    end

    def eligible_items
      scope = Plugent::CatalogueItem.where(account_id: @account_id, status: 'visible', kind: 'product')
      scope.where(stock: nil).or(scope.where(stock: 1..))
    end

    def valid_reference?(item, image_id)
      Plugent::CatalogueImage.exists?(account_id: @account_id, catalogue_item_id: item.id, id: image_id,
                                     photo_embedding_version: PhotoEncoder::VERSION)
    end

    def card(item, image_id)
      fields = %w[name sku price_bdt stock]
      fields << 'reference_photo' if image_id
      { id: item.id, name: item.name, sku: item.sku, price_bdt: item.price_bdt && Plugent::Money.format(item.price_bdt), stock: item.stock,
        source: { kind: 'photo_candidate', id: Base64.urlsafe_encode64("item:#{item.id}"), label: item.name,
                  revision: item.revision, fields_used: fields, reference_id: image_id } }
    end

    def in_shop(&)
      Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true, &)
    end
  end
end
