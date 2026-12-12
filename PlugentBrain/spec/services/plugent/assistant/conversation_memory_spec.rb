# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ConversationMemory do
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:memory) { described_class.new(redis: redis, ttl: 60, max_messages: 4) }
  let(:session_a) { "preview:#{SecureRandom.uuid}" }
  let(:session_b) { "preview:#{SecureRandom.uuid}" }

  after do
    memory.clear(account_id: 101, session_key: session_a)
    memory.clear(account_id: 101, session_key: session_b)
    memory.clear(account_id: 202, session_key: session_a)
  end

  it 'persists a bounded recent window with TTL and trims older turns' do
    memory.append(account_id: 101, session_key: session_a, user_message: 'turn 1', assistant_message: 'reply 1')
    memory.append(account_id: 101, session_key: session_a, user_message: 'turn 2', assistant_message: 'reply 2')
    memory.append(account_id: 101, session_key: session_a, user_message: 'turn 3', assistant_message: 'reply 3')

    history = memory.read(account_id: 101, session_key: session_a)
    expect(history).to eq([
                            { role: 'user', content: 'turn 2' },
                            { role: 'assistant', content: 'reply 2' },
                            { role: 'user', content: 'turn 3' },
                            { role: 'assistant', content: 'reply 3' }
                          ])

    key = "plugent:assistant:memory:101:#{Digest::SHA256.hexdigest(session_a)}"
    expect(redis.ttl(key)).to be_between(1, 60)
  end

  it 'isolates conversation history across shops and preview sessions' do
    memory.append(account_id: 101, session_key: session_a, user_message: 'Shop 101 secret', assistant_message: 'Shop 101 reply')

    expect(memory.read(account_id: 202, session_key: session_a)).to be_empty
    expect(memory.read(account_id: 101, session_key: session_b)).to be_empty

    memory.clear(account_id: 101, session_key: session_a)
    expect(memory.read(account_id: 101, session_key: session_a)).to be_empty
  end
end
