# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PhotoWarmHue do
  def swatch(rgb)
    Vips::Image.black(48, 48, bands: 3).new_from_image(rgb).copy(interpretation: :srgb).write_to_buffer('.webp')
  end

  it 'distinguishes supported tan and reddish-brown samples despite both being warm' do
    tan = described_class.measure(swatch([140, 111, 80]))
    burgundy = described_class.measure(swatch([100, 51, 36]))

    expect(described_class.conflict?(tan, burgundy)).to be(true)
  end

  it 'does not treat a brightness change with similar hue as a conflict' do
    tan = described_class.measure(swatch([155, 121, 87]))
    shaded_tan = described_class.measure(swatch([108, 84, 60]))

    expect(tan).to be_a(Float)
    expect(shaded_tan).to be_a(Float)
    expect(described_class.conflict?(tan, shaded_tan)).to be(false)
  end

  it 'abstains on neutral samples and unreadable reference bytes' do
    expect(described_class.measure(swatch([123, 123, 123]))).to be_nil
    expect(described_class.measure('invalid')).to be_nil
    expect(described_class.conflict?(0.5, nil)).to be(false)
  end
end
