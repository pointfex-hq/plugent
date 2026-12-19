# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PhotoColourHint do
  it 'reads explicit colour cues in Bangla, Banglish and English' do
    expect(described_class.from_caption('নীল শার্টটি আছে?')).to eq(:blue)
    expect(described_class.from_caption('Kalo jacket ta chai')).to eq(:black)
    expect(described_class.from_caption('Do you carry the reddish-brown one?')).to eq(:red_brown)
  end

  it 'uses only the primary catalogue colour before accents' do
    expect(described_class.from_catalogue('Black with turquoise and gold accents')).to eq(:black)
    expect(described_class.from_catalogue('Warm tan with cream trim')).to eq(:tan)
  end

  it 'leaves unrecognized and conflicting cues unset' do
    expect(described_class.from_caption('Black or green?')).to be_nil
    expect(described_class.from_caption('Does this come in medium?')).to be_nil
    expect(described_class.from_catalogue(nil)).to be_nil
  end

  it 'ignores an explicitly excluded colour' do
    expect(described_class.from_caption('Not black, the blue shirt')).to eq(:blue)
    expect(described_class.from_caption('Kalo ta na, nil ta dekhan')).to eq(:blue)
  end
end
