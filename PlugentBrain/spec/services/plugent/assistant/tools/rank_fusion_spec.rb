# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::Tools::RankFusion do
  row = Data.define(:id)
  let(:rows) { (1..5).index_with { |id| row.new(id) } }

  it 'keeps the keyword order exactly when there is no meaning match' do
    expect(described_class.merge(rows.values_at(3, 1, 2), []).map(&:id)).to eq([3, 1, 2])
  end

  it 'raises rows found both ways and puts the keyword row first at equal rank' do
    merged = described_class.merge(rows.values_at(1, 2, 3), rows.values_at(4, 3))

    expect(merged.map(&:id)).to eq([3, 1, 4, 2])
  end
end
