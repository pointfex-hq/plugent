# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewText do
  it 'rejects malformed, blank and oversized buyer input before dispatch' do
    [nil, 42, "\xFF".dup.force_encoding('UTF-8'), "A\0B", "　", 'a' * 2001].each do |message|
      expect(described_class.valid_text?(message)).to be_falsey
    end
    expect(described_class.valid_text?('ক' * 2000)).to be(true)
  end

  it 'reads both persisted and typed history without treating unknown entries as messages' do
    message = Plugent::Assistant::ProviderContract.user_message('Paper weight?')
    expect(described_class.extract_history_entry(message)).to eq(['user', 'Paper weight?'])
    expect(described_class.extract_history_entry('role' => 'user', 'content' => 'দাম')).to eq(['user', 'দাম'])
    expect(described_class.extract_history_entry('untyped')).to eq([nil, nil])
  end

  it 'keeps localized fallback independent of conversation routing' do
    expect(described_class.fallback_reply('bn')).to include('দুঃখিত')
    expect(described_class.fallback_reply(nil)).to eq(described_class.fallback_reply('en'))
  end
end
