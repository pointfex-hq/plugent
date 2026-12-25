# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewOperations do
  it 'separates failure stages, hides unpriced averages and stores counters only' do
    redis = described_class.connection
    key = "test:#{SecureRandom.uuid}"
    allow(described_class).to receive(:key).and_return(key)
    payload = { outcome: 'answer', reply_text: 'private marker', sources: [{ fields_used: ['price'] }],
                trace: { attempts: 1, settled_micro_bdt: 25_000, prompt_bytes: 70, events: [{ type: 'output_rejected' }] } }
    described_class.record(payload, redis: redis)
    expect(described_class.today(redis: redis)).to include(per_unit: '0.025000', rejected: 1, verified: 1, missing: 0)
    described_class.record({ outcome: 'safe_fallback', trace: { attempts: 1, events: [{ type: 'provider_error' }] } }, redis: redis)
    expect(described_class.today(redis: redis)).to include(turns: 2, provider_errors: 1, missing: 1, fallbacks: 1)
    expect(described_class.today(redis: redis)).not_to have_key(:per_unit)
    expect(redis.hgetall(key).values).to all(match(/\A\d+\z/))
  ensure
    redis&.del(key)
  end
end
