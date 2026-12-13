# frozen_string_literal: true

require 'vips'

# Secondary check on a short list only. A palette can veto a visual
# suggestion, never introduce a product or bypass tenant eligibility.
class Plugent::Assistant::PhotoPalette
  SIDE = 48
  # Narrow catalogue items may occupy only 5% of the frame.
  MIN_FOREGROUND = (SIDE * SIDE * 0.05).ceil
  MIN_OVERLAP = 0.50
  BIN_WIDTH = 48
  OFFSETS = [0, BIN_WIDTH / 2].freeze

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
    @query.zip(sample).sum do |query_bins, reference_bins|
      query_bins.sum { |bin, weight| [weight, reference_bins.fetch(bin, 0)].min }
    end.fdiv(OFFSETS.size)
  end

  def sample(bytes)
    image = Vips::Image.webpload_buffer(bytes, access: :sequential).colourspace(:srgb)
    image = image.flatten(background: [255, 255, 255]) if image.has_alpha?
    image.resize(SIDE.to_f / image.width, vscale: SIDE.to_f / image.height).cast(:uchar)
  end

  def histogram(bytes)
    pixels = sample(bytes).write_to_memory.bytes.each_slice(3).reject { |rgb| rgb.min >= 225 }
    return if pixels.size < MIN_FOREGROUND

    # Average two grids half a bin apart so a small lighting change can cross
    # one boundary without discarding the entire colour match.
    OFFSETS.map { |offset| distribution(pixels, offset) }
  rescue Vips::Error
    nil
  end

  def distribution(pixels, offset)
    bins = pixels.map { |rgb| rgb.map { |channel| (channel + offset) / BIN_WIDTH } }
    bins.tally.transform_values { |count| count.fdiv(pixels.size) }
  end
end
