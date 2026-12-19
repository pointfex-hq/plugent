# frozen_string_literal: true

class Plugent::Assistant::PhotoMatches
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

  def initialize(account_id:, actor:, encoder: Plugent::Assistant::PhotoEncoder.new, budget: Plugent::Assistant::ReplyBudget.new)
    @account_id = account_id
    @actor = actor
    @candidate = Plugent::Assistant::PhotoCandidate.new(account_id)
    @encoder = encoder
    @budget = budget
  end

  def call(bytes, language:, text:)
    labels = REPLIES.fetch(language, REPLIES.fetch('en'))
    caption = Plugent::Assistant::Router.new.normalize(text.to_s).gsub(Plugent::Assistant::Router::SKU, ' ')
    requested_colour = Plugent::Assistant::PhotoColourHint.from_caption(caption)
    size = caption.match(Plugent::Assistant::Router::VARIANT)&.captures&.compact&.first
    cards = direct_cards(text, requested_colour, size)
    if cards.empty?
      limit = @budget.reserve_photo(@account_id)
      return limit_response(limit, language) if limit

      cards = visual_cards(bytes, requested_colour, size, text.blank?)
    end
    match_response(cards, language, labels)
  rescue Plugent::Assistant::PhotoEncoder::Unavailable
    { outcome: 'clarify', reason_code: 'photo_encoder_unavailable', language: language, reply_text: labels.fetch(1), cards: [], sources: [] }
  end

  def refresh(turn)
    return turn if turn[:cards].blank?

    cards = in_shop do
      turn.fetch(:cards).filter_map { |candidate| refreshed_card(candidate) }
    end
    return turn.merge(cards: cards, sources: cards.map { |entry| entry.fetch(:source) }) unless cards.empty?

    turn.merge(cards: [], sources: [], outcome: 'clarify', reason_code: 'photo_no_match',
               reply_text: REPLIES.fetch(turn[:language], REPLIES.fetch('en')).last)
  end

  private

  def limit_response(limit, language)
    labels = limit == 'shop_quota_exceeded' ? DAILY_LIMIT_REPLIES : LIMIT_REPLIES
    { outcome: 'clarify', reason_code: limit, reply_text: labels.fetch(language, labels.fetch('en')), sources: [], cards: [] }
  end

  def match_response(cards, language, labels)
    { outcome: cards.empty? ? 'clarify' : 'answer', reason_code: cards.empty? ? 'photo_no_match' : 'photo_candidates',
      language: language, reply_text: labels.fetch(cards.empty? ? 1 : 0), cards: cards, sources: cards.pluck(:source) }
  end

  def refreshed_card(candidate)
    item = eligible_items.find_by(id: candidate.fetch(:id))
    image_id = candidate.dig(:source, :reference_id)
    return unless item && (!image_id || valid_reference?(item, image_id))

    @candidate.call(item, image_id, candidate[:requested_colour]&.to_sym, candidate[:requested_size])
  end

  def indexed_images
    Plugent::CatalogueImage.where(account_id: @account_id, photo_embedding_version: Plugent::Assistant::PhotoEncoder::VERSION,
                                  catalogue_item_id: eligible_items.select(:id))
  end

  def visual_cards(bytes, requested_colour, size, caption_free)
    query_hue = Plugent::Assistant::PhotoWarmHue.measure(bytes) unless requested_colour
    cards = query_cards(bytes, requested_colour, query_hue, size)
    return cards unless caption_free && cards.any?

    filter_palette(cards, bytes)
  end

  def filter_palette(cards, bytes)
    palette = Plugent::Assistant::PhotoPalette.new(bytes)
    samples = in_shop do
      cards.map do |entry|
        image_id = entry.fetch(:source).fetch(:reference_id)
        indexed_images.where(catalogue_item_id: entry.fetch(:id)).in_order_of(:id, [image_id], filter: false)
                      .order(:id).limit(2).pluck(:id, :bytes)
      end
    end
    cards.zip(samples).filter_map do |entry, views|
      next unless views.first&.first == entry.dig(:source, :reference_id)

      entry if palette.compatible?(views.map(&:last))
    end
  end

  def query_cards(bytes, requested_colour, query_hue, size)
    vectors = @encoder.query(bytes)
    cards = ranked_cards(vectors, requested_colour, query_hue, size)
    return cards if cards.any? || vectors.empty?

    ranked_cards(@encoder.query(bytes, balanced: true), requested_colour, query_hue, size)
  end

  def direct_cards(text, requested_colour, size)
    normalized = Plugent::Assistant::Router.new.normalize(text.to_s)
    codes = normalized.scan(Plugent::Assistant::Router::SKU).uniq
    return [] if normalized.blank? || codes.size > 1

    in_shop do
      item = eligible_items.find_by(normalized_sku: codes.first || normalized)
      item ? [@candidate.call(item, nil, requested_colour, size)].compact : []
    end
  end

  def ranked_cards(vectors, requested_colour, query_hue, size)
    return [] if vectors.empty?

    in_shop do
      scope = indexed_images
      candidates = vectors.flat_map { |vector| nearest_references(scope, vector) }
                          .sort_by { |image_id, item_id, distance| [distance, item_id, image_id] }
      eligible_cards(candidates.uniq(&:first), requested_colour, scope, query_hue, size)
    end
  end

  def nearest_references(scope, vector)
    query = scope.nearest_neighbors(:photo_embedding, vector, distance: 'cosine').limit(4 * MAX_CARDS)
    query.reselect(:id, :catalogue_item_id, query.select_values.last).map do |row|
      [row.id, row.catalogue_item_id, row.neighbor_distance.to_f]
    end
  end

  def eligible_cards(candidates, requested_colour, scope, query_hue, size)
    records = candidate_items(candidates)
    cards = {}
    candidates.each do |image_id, item_id, distance|
      item = records[item_id]
      break if shortlist_complete?(cards, distance)
      next unless eligible_candidate?(item, cards, requested_colour, distance)
      next unless consistent_reference?(scope, image_id, query_hue)

      candidate = @candidate.call(item, image_id, requested_colour, size)
      cards[item_id] = [candidate, distance] if candidate
    end
    cards.values.map(&:first)
  end

  def candidate_items(candidates)
    eligible_items.where(id: candidates.map(&:second).uniq).index_by(&:id)
  end

  def shortlist_complete?(cards, distance)
    cards.size >= MAX_CARDS || (cards.any? && distance - cards.values.first.last > CLOSE_GAP)
  end

  def eligible_candidate?(item, cards, colour, distance)
    item && !cards.key?(item.id) && acceptable?(item, colour, 1 - distance)
  end

  def consistent_reference?(scope, image_id, query_hue)
    return true unless query_hue

    bytes = scope.where(id: image_id).pick(:bytes)
    bytes && !Plugent::Assistant::PhotoWarmHue.conflict?(query_hue, Plugent::Assistant::PhotoWarmHue.measure(bytes))
  end

  def acceptable?(item, requested_colour, similarity)
    recorded = Plugent::Assistant::PhotoColourHint.from_catalogue(item.custom_fields['colour']) if requested_colour
    threshold = recorded && recorded == requested_colour ? CORROBORATED_MIN_SIMILARITY : MIN_SIMILARITY
    similarity >= threshold
  end

  def eligible_items
    scope = Plugent::Facts.source::CatalogueItem.where(account_id: @account_id, status: 'visible', kind: 'product')
    scope.where(stock: nil).or(scope.where(stock: 1..))
  end

  def valid_reference?(item, image_id)
    Plugent::CatalogueImage.exists?(account_id: @account_id, catalogue_item_id: item.id, id: image_id,
                                    photo_embedding_version: Plugent::Assistant::PhotoEncoder::VERSION)
  end

  def in_shop(&)
    Plugent::Facts.published do
      Plugent::ShopContext.with(account_id: @account_id, actor: @actor, owner: true, &)
    end
  end
end
