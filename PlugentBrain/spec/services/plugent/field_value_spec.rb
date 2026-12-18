# frozen_string_literal: true

module Plugent; end
require_relative '../../../app/services/plugent/field_value'

RSpec.describe Plugent::FieldValue do
  it 'separates a skipped input from a clear, an unchanged value and a false answer' do
    expect(described_class.patch('boolean', {}, 'x')).to eq([:absent])
    expect(described_class.patch('boolean', { 'x' => nil }, 'x')).to eq([:clear])
    expect(described_class.patch('boolean', { 'x' => false }, 'x', previous: false)).to eq([:unchanged])
    expect(described_class.patch('boolean', { 'x' => false }, 'x')).to eq([:set, false])
  end

  it 'preserves identifiers and types quantities without floating point' do
    expect(described_class.decode('text', '005')).to eq('005')
    expect(described_class.decode('integer', '012')).to eq(12)
    expect(described_class.decode('decimal', '001.00000000001')).to eq('1.00000000001')
    expect(described_class.decode('decimal', '-0.000')).to eq('0')
  end

  it 'keeps explicit states separate from literal labels' do
    expect(described_class.decode('boolean', false)).to be(false)
    expect(described_class.decode('integer', 0)).to eq(0)
    expect(described_class.decode('integer', '')).to eq('')
    expect(described_class.decode('text', 'unknown')).to eq('unknown')
    expect(described_class.decode('integer', { 'state' => 'unknown' })).to eq('state' => 'unknown')
  end

  it 'rejects coercion, unapproved options and embedded instructions in state objects' do
    [['boolean', 0], ['integer', '1.2'], ['decimal', 0.3], ['decimal', '1e3'], ['choice', 'B'],
     ['text', nil], ['text', { 'state' => 'varies', 'extra' => true }]].each do |type, value|
      expect { described_class.decode(type, value, choices: ['A']) }.to raise_error(ArgumentError)
    end
    expect(described_class.decode('choice', 'A', choices: ['A'])).to eq('A')
  end
end
