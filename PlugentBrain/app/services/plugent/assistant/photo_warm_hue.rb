# frozen_string_literal: true

require 'vips'

module Plugent::Assistant
  module PhotoWarmHue
    SAMPLE_SIZE = 24
    MIN_WARM_SHARE = 0.45
    MIN_CHROMA = 27
    RED_RANGE = (66..246).freeze
    CONFLICT_DISTANCE = 0.24

    def self.measure(bytes)
      image = Vips::Image.webpload_buffer(bytes, access: :sequential).colourspace(:srgb)
      image = image.flatten(background: [255, 255, 255]) if image.has_alpha?
      width = [image.width / 2, 1].max
      height = [image.height / 2, 1].max
      center = image.crop((image.width - width) / 2, (image.height - height) / 2, width, height)
      sample = center.resize(SAMPLE_SIZE.to_f / width, vscale: SAMPLE_SIZE.to_f / height).cast(:uchar)
      warm_hues = sample.write_to_memory.bytes.each_slice(3).filter_map do |red, green, blue|
        chroma = red - blue
        next unless RED_RANGE.cover?(red) && red >= green && green >= blue && chroma >= MIN_CHROMA

        (green - blue).fdiv(chroma)
      end
      return nil if warm_hues.size < sample.width * sample.height * MIN_WARM_SHARE

      warm_hues.sort[warm_hues.size / 2]
    rescue Vips::Error
      nil
    end

    # Only strong disagreement between two readable warm-colour samples is actionable.
    def self.conflict?(left, right)
      return false unless left && right

      (left - right).abs >= CONFLICT_DISTANCE
    end
  end
end
