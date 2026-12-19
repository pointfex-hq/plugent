# frozen_string_literal: true

# Called inside the authenticated shop context, both on initial match and refresh.
class Plugent::Assistant::PhotoCandidate
  def initialize(account_id)
    @account_id = account_id
  end

  def call(item, image_id, requested_colour, size)
    recorded = Plugent::Assistant::PhotoColourHint.from_catalogue(item.custom_fields['colour']) if requested_colour
    variant = eligible_variant(item, size, requested_colour, recorded) if size || (requested_colour && recorded != requested_colour)
    return if variant == :unavailable

    build_card(item, image_id, requested_colour, size, variant)
  end

  private

  def build_card(item, image_id, requested_colour, size, variant)
    offer = variant || item
    price = offer.price_bdt
    stock = offer.stock
    fields = %w[name sku price_bdt stock]
    fields << 'reference_photo' if image_id
    source = { kind: 'photo_candidate', id: Base64.urlsafe_encode64("item:#{item.id}"), label: item.name,
               revision: item.revision, fields_used: fields, reference_id: image_id }
    if variant
      source[:variant_id] = variant.id
      source[:variant_revision] = variant.revision
    end
    { id: item.id, name: item.name, sku: item.sku, price_bdt: price && Plugent::Money.format(price), stock: stock, source: source,
      requested_colour: requested_colour&.to_s, requested_size: size }
  end

  def eligible_variant(item, size, colour, product_colour)
    variants = Plugent::Facts.source::CatalogueVariant.where(account_id: @account_id, catalogue_item_id: item.id).order(:id).limit(51).to_a
    return :unavailable if variants.size > 50

    matches = variants.select do |variant|
      matches_options?(variant.options, size, colour, product_colour)
    end
    return :unavailable unless matches.one? && matches.first.stock != 0

    matches.first
  end

  def matches_options?(options, size, colour, product_colour)
    variant_colour = Plugent::Assistant::PhotoColourHint.from_catalogue(options['color'] || options['colour'])
    (!size || options['size'].to_s.casecmp?(size)) && (!colour || colour == (variant_colour || product_colour))
  end
end
