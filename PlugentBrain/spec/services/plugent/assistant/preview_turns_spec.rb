# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewTurns do
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:store) { described_class.new(account_id: 90, actor_id: 91, redis: redis) }
  let(:memory) { Plugent::Assistant::ConversationMemory.new(redis: redis) }
  let(:state) { Plugent::Assistant::ConversationState.new(redis: redis) }
  let(:id) { SecureRandom.uuid }
  let(:session) { "preview:#{row.fetch(:session_key)}" }
  let(:row) do
    store.create(request_id: id, text: 'Staff please', preview_session_id: nil, policy_revision: 3)
    store.claim(id)
  end

  after do
    memory.clear(account_id: 90, session_key: session)
    redis.del("plugent:test_chat:90:91:#{id}", Plugent::Assistant::ConversationState.redis_key(90, session))
  end

  def accept(reason = 'staff_requested')
    result = { outcome: 'would_handoff', reason_code: reason }
    proposal = { expected_version: 0, state: { 'policy_revision' => 3 } }
    store.complete_with_memory(id, row, result, memory: memory, memory_proposal: proposal)
  end

  it 'commits waiting once, without appending messages, and preserves it across a later cancellation' do
    expect(accept).to be(true)
    expect(accept('duplicate')).to be(false)
    store.cancel(id)
    expect(state.waiting_reason(90, session)).to eq('staff_requested')
    expect(state.waiting_reason(92, session)).to be_nil
    expect(memory.read_snapshot(account_id: 90, session_key: session)).to include(version: 1, history: [])
  end

  it 'rejects a cancelled handoff and leaves the next turn eligible' do
    row
    store.cancel(id)
    expect(accept).to be(false)
    expect(state.waiting_reason(90, session)).to be_nil
  end

  it 'cannot put a newer selection into waiting' do
    memory.commit_proposal(account_id: 90, session_key: session, proposal: { state: { 'policy_revision' => 3 } }, expected_version: 0)
    accept
    expect(store.show(id)).to include(reason_code: 'stale_context')
    expect(state.waiting_reason(90, session)).to be_nil
  end

  it 'defers photo handoffs until the turn is accepted' do
    photo_state = Plugent::Assistant::PreviewConversationState.new(redis: redis)
    photo_state.apply(90, session, 'safety_emergency')
    expect(state.waiting_reason(90, session)).to be_nil
    accept('safety_emergency')
    expect(state.waiting_reason(90, session)).to eq('safety_emergency')
  end
end
