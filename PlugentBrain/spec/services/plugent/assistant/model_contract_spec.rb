# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ModelContract do
  it 'rejects unknown actions, arbitrary arguments and FAQ topics without an approved policy' do
    expect(described_class.interpret('{"intent":"place_order"}')).to be_nil
    expect(described_class.interpret('{"intent":"price","account_id":2}')).to be_nil
    expect(described_class.interpret('{"intent":"faq","topic":"private_notes"}')).to be_nil
    expect(described_class.interpret('{"intent":"faq","topic":"return"}')).to include('topic' => 'return')
  end

  it 'rejects omitted facts, malformed output, repeated facts and unsupported promises' do
    expect(described_class.compose('{"opening":"direct","order":[1,0],"advice":"none"}', 2)).to be_present
    expect(described_class.compose('{"opening":"direct","order":[0,0],"advice":"none"}', 2)).to be_nil
    expect(described_class.compose('{"opening":"direct","order":[0],"advice":"none"}', 2)).to be_nil
    expect(described_class.compose('{"opening":"direct","order":[0],"advice":"none","text":"Staff will call shortly."}', 1)).to be_nil
    expect(described_class.compose('unfinished', 1)).to be_nil
  end
end
