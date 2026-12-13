# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PhotoPalette do
  def image(rgb)
    (Vips::Image.black(96, 96) + rgb).cast(:uchar).write_to_buffer('.webp')
  end

  it 'requires colour agreement with at least one view when the foreground is measurable' do
    query = described_class.new(image([25, 70, 180]))
    expect(query.compatible?([image([215, 20, 30]), image([20, 65, 185])])).to be(true)
    expect(query.compatible?([image([215, 20, 30]), image([50, 165, 30])])).to be(false)
  end

  it 'keeps nearly identical colours on opposite sides of a histogram boundary' do
    query = described_class.new(image([90, 70, 180]))
    expect(query.compatible?([image([100, 70, 180])])).to be(true)
  end

  it 'uses a narrow foreground against white when comparing references' do
    strip = Vips::Image.black(8, 96) + [25, 70, 180]
    canvas = (Vips::Image.black(96, 96) + [255, 255, 255]).insert(strip, 44, 0)
    query = described_class.new(canvas.cast(:uchar).write_to_buffer('.webp'))
    expect(query.compatible?([image([50, 165, 30])])).to be(false)
  end

  it 'does not infer disagreement from a white backdrop or unreadable sample' do
    expect(described_class.new(image([255, 255, 255])).compatible?([image([45, 55, 120])])).to be(true)
    expect(described_class.new('bad').compatible?([image([180, 40, 40])])).to be(true)
  end
end
