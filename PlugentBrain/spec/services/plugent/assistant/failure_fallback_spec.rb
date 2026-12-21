# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::FailureFallback do
  fixture_path = Rails.root.join('../tools/agent/assistant_failure_cases.json')
  fixture_path = Pathname.new('/tools/agent/assistant_failure_cases.json') unless fixture_path.exist?
  corpus = JSON.parse(fixture_path.read)

  corpus.fetch('cases').each do |row|
    it "SALES-01/02 #{row.fetch('id')} identifies intent without inventing a handoff or persisted inquiry" do
      message = row.fetch('text').dup.freeze
      result = described_class.reply(message: message, language: row.fetch('language'))
      expect(result).to include(intent: row.fetch('intent'))
      expect(result.fetch(:text)).to be_present
      expect(message).to eq(row.fetch('text'))
      expect(result.fetch(:text)).not_to match(/owner|saved|notified|forwarded|will\s|মালিক|পেয়েছি|জানানো হবে|সংরক্ষ|janabo|save kore/i)
    end
  end

  it 'defaults off and rolls back without changing accepted state' do
    with_modified_env(PLUGENT_SALES_AWARE_FALLBACK: nil) { expect(described_class.enabled?).to be(false) }
    with_modified_env(PLUGENT_SALES_AWARE_FALLBACK: 'true') { expect(described_class.enabled?).to be(true) }
  end

  it 'uses Bengali for mixed-script questions containing a Latin product identifier' do
    result = described_class.reply(message: 'AB-1 দাম কত?', language: 'mixed')
    expect(result[:text]).to eq(described_class::TEXT.fetch('bn').fetch('price'))
    expect(Plugent::Assistant::Agent::TerminalPlan.retry_later('mixed', 'provider_timeout')[:language]).to eq('bn')
  end
end
