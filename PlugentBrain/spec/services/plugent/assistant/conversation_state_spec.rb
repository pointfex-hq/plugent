# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ConversationState do
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:state) { described_class.new(redis: redis) }
  let(:conversation) { "preview:#{SecureRandom.uuid}" }
  let(:key) { "plugent:assistant:conversation:72:#{Digest::SHA256.hexdigest(conversation)}" }

  after do
    redis.del(key, "#{key}:item", "#{key}:area", "#{key}:pair")
    redis.close
  end

  it 'expires preview metadata alongside remembered facts' do
    state.apply(72, conversation, nil, context: { product: [11, 12], delivery_area: 'Banani DNCC' })

    expect(redis.ttl(key)).to be_between(1, described_class::CONTEXT_TTL)
    expect(state.remembered_context(72, conversation)).to include(item_id: 11, variant_id: 12, remembered_area: 'Banani DNCC')
  end

  it 'expires a preview waiting state without resuming it before expiry' do
    state.apply(72, conversation, 'human_needed')

    expect(state.apply(72, conversation, nil)).to include(waiting_reason: 'human_needed')
    expect(redis.ttl(key)).to be_between(1, described_class::CONTEXT_TTL)
    redis.expire(key, 0)
    expect(state.waiting_reason(72, conversation)).to be_nil
  end

  it 'expires a preview clarification created before a completed reply' do
    expect(state.first_zone_question?(72, conversation)).to be true
    expect(state.first_zone_question?(72, conversation)).to be false
    expect(redis.ttl(key)).to be_between(1, described_class::CONTEXT_TTL)
  end

  context 'with a live conversation' do
    let(:conversation) { "inbox:#{SecureRandom.uuid}" }

    it 'retains live human takeover until an explicit transition' do
      state.apply(72, conversation, 'human_needed')

      expect(redis.ttl(key)).to eq(-1)
      expect(state.apply(72, conversation, nil)).to include(waiting_reason: 'human_needed')
    end
  end
end
