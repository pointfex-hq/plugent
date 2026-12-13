# frozen_string_literal: true

require 'vips'

# Secondary check on a short list only. A palette can veto a visual
# suggestion, never introduce a product or bypass tenant eligibility.
class Plugent::Assistant::PhotoPalette
  SIDE = 48
  MIN_FOREGROUND = SIDE * SIDE / 10
  MIN_OVERLAP = 0.50

  def initialize(bytes)
    @query = histogram(bytes)
  end

  def compatible?(references)
    return true unless @query

    samples = references.filter_map { |bytes| histogram(bytes) }
    samples.empty? || samples.any? { |sample| overlap(sample) >= MIN_OVERLAP }
  end

  private

  def overlap(sample)
    @query.sum { |bin, weight| [weight, sample.fetch(bin, 0)].min }
  end

  def sample(bytes)
    image = Vips::Image.webpload_buffer(bytes, access: :sequential).colourspace(:srgb)
    image = image.flatten(background: [255, 255, 255]) if image.has_alpha?
    image.resize(SIDE.to_f / image.width, vscale: SIDE.to_f / image.height).cast(:uchar)
  end

  def histogram(bytes)
    bins = sample(bytes).write_to_memory.bytes.each_slice(3).filter_map do |rgb|
      rgb.map { |channel| channel / 48 } if rgb.min < 225
    end
    return if bins.size < MIN_FOREGROUND

    bins.tally.transform_values { |count| count.fdiv(bins.size) }
  rescue Vips::Error
    nil
  end
end
