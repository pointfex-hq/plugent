# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewTurns do
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:store) { described_class.new(account_id: 90, actor_id: 91, redis: redis) }
  let(:memory) { Plugent::Assistant::ConversationMemory.new(redis: redis) }
  let(:state) { Plugent::Assistant::ConversationState.new(redis: redis) }
  let(:id) { SecureRandom.uuid }
  let(:session) { "preview:#{row.fetch(:session_key)}" }
  let(:sessions) { [] }
  let(:row) do
    store.create(request_id: id, text: 'Staff please', preview_session_id: nil, policy_revision: 3)
    store.claim(id).tap { |claim| sessions << "preview:#{claim.fetch(:session_key)}" }
  end

  after do
    sessions.each do |claimed_session|
      memory.clear(account_id: 90, session_key: claimed_session)
      redis.del(Plugent::Assistant::ConversationState.redis_key(90, claimed_session))
    end
    redis.del("plugent:test_chat:90:91:#{id}")
  end

  it 'pins the admission generation privately across queueing and replay' do
    control = Plugent::Assistant::LlmControlStore.new.current
    store.create(request_id: id, preview_session_id: nil, text: 'hello')
    expect(store.show(id)).not_to have_key(:expected_generation)
    expect(store.claim(id)[:expected_generation]).to eq(control.generation)
  end

  it 'atomically replaces an unaccepted text turn and fences the old worker', :aggregate_failures do
    first = store.create(request_id: id, text: "Nila black\nL er dam?", preview_session_id: nil, policy_revision: 3)
    old = store.claim(id)
    other_worker = described_class.new(account_id: 90, actor_id: 91)
    replacement_id = SecureRandom.uuid
    replacement = other_worker.create(
      request_id: replacement_id, preview_session_id: first.fetch(:preview_session_id),
      text: "na XL\nSylhet e kal pabo?", policy_revision: 3,
      replacement: { 'turn_id' => id, 'previous_text' => "Nila black\nL er dam?" }
    )
    newest = other_worker.claim(replacement_id)
    expect(replacement[:sequence]).to be > first[:sequence]
    expect(store.current_claim?(id, old[:claim_token])).to be(false)
    expect(store.complete(id, old, { outcome: 'answer', reply_text: 'Old L price' })).to be_falsey
    expect(store.show(id)).to include(status: 'superseded', reason_code: 'superseded')
    expect(newest[:text]).to eq("Nila black\nL er dam?\nna XL\nSylhet e kal pabo?")
    matcher = Plugent::Assistant::Agent::VariantMatcher.new(newest[:text])
    expect(matcher.matches_saved_options?({ 'size' => 'L', 'color' => 'black' })).to be(false)
    expect(matcher.matches_saved_options?({ 'size' => 'XL', 'color' => 'black' })).to be(true)
    expect(other_worker.complete(replacement_id, newest, { outcome: 'answer', reply_text: 'Current XL reply' })).to be_truthy
  ensure
    redis.del("plugent:test_chat:90:91:#{replacement_id}") if replacement_id
  end

  it 'rejects a stale replacement or changed draft while keeping the active claim', :aggregate_failures do
    first = store.create(request_id: id, text: 'L price?', preview_session_id: nil)
    active = store.claim(id)
    expect do
      store.create(request_id: SecureRandom.uuid, text: 'XL instead', preview_session_id: first.fetch(:preview_session_id),
                   replacement: { 'turn_id' => id, 'previous_text' => 'incorrect original text' })
    end.to raise_error(Plugent::RequestError)
    expect(store.current_claim?(id, active[:claim_token])).to be(true)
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

  describe 'interruption recovery' do
    let(:key) { "plugent:test_chat:90:91:#{id}" }

    it 'keeps polling errors retryable without revealing Redis details' do
      row
      allow(redis).to receive(:eval).and_raise(Redis::BaseError, 'sensitive-host')
      expect { store.show(id) }.to raise_error(Plugent::RequestError) do |error|
        expect(error.message).not_to include('sensitive-host')
      end
    end

    it 'bounds queued photos and never exposes expired bytes' do
      photos = instance_double(Plugent::Assistant::PreviewPhotoPayloads, set: true)
      photo_store = described_class.new(account_id: 90, actor_id: 91, redis: redis, photos: photos)
      photo_store.create(request_id: id, text: 'Caption', preview_session_id: nil, photo: 'image')
      redis.expire(key, 230)
      expect(photo_store.show(id)).to include(status: 'failed', reason_code: 'preview_queue_timeout')
      expect(photo_store.claim(id)).to be_nil
      expect(redis.get(key)).not_to include('Caption', 'image')
      redis.del(key)
      expect { photo_store.show(id) }.to raise_error(Plugent::RequestError)
    end

    it 'fails a lost enqueue without executing the late delivery' do
      store.create(request_id: id, text: 'Staff please', preview_session_id: nil)
      redis.expire(key, 1600)
      expect(store.claim(id)).to be_nil
      expect(store.show(id)).to include(status: 'failed', reason_code: 'preview_queue_timeout')
      expect(redis.get(key)).not_to include('Staff please')
    end

    it 'rejects late memory and handoff completion even before polling' do
      row
      redis.expire(key, 1500)
      expect(accept).to be(false)
      expect(state.waiting_reason(90, session)).to be_nil
      expect(memory.read_snapshot(account_id: 90, session_key: session)[:version]).to eq(0)
      expect(store.show(id)).to include(status: 'failed', reason_code: 'preview_worker_timeout')
    end

    it 'never reclaims uncertain work and returns a stable failure on replay' do
      row
      expect(store.claim(id)).to be_nil
      redis.expire(key, 1500)
      failed = store.show(id)
      expect(failed).to include(status: 'failed', reason_code: 'preview_worker_timeout')
      expect(store.create(request_id: id, text: 'Staff please', preview_session_id: nil)).to eq(failed)
      expect(store.complete(id, row, { outcome: 'answer' })).to be_falsey
      expect(failed.keys).not_to include(:claim_token, :minimum_ttl, :text)
    end

    it 'fences a former worker after expiry and deliberate ID reuse' do
      old = row
      redis.del(key)
      store.create(request_id: id, text: 'New question', preview_session_id: nil)
      current = store.claim(id)
      expect(store.complete(id, old, { outcome: 'answer' })).to be_falsey
      expect(store.complete(id, current, { outcome: 'clarify' })).to be_truthy
      expect(store.show(id)).to include(outcome: 'clarify')
    end

    it 'enforces one active turn per session, allows identical replay, and releases on completion or cancel' do
      first = store.create(request_id: id, text: 'First question', preview_session_id: nil, policy_revision: 3)
      session_token = first.fetch(:preview_session_id)

      expect(store.create(request_id: id, text: 'First question', preview_session_id: session_token, policy_revision: 3))
        .to include(turn_id: id, status: 'queued')

      second_id = SecureRandom.uuid
      busy_call = lambda do
        store.create(request_id: second_id, text: 'Second concurrent question', preview_session_id: session_token, policy_revision: 3)
      end
      expect(&busy_call).to raise_error(Plugent::RequestError) do |err|
        expect(err.status).to eq(:conflict)
        expect(err.code).to eq('preview_turn_busy')
      end

      claimed = store.claim(id)
      store.complete(id, claimed, { outcome: 'answer', reply_text: 'Done' })
      second = store.create(request_id: second_id, text: 'Second concurrent question', preview_session_id: session_token, policy_revision: 3)
      expect(second).to include(turn_id: second_id, status: 'queued')

      store.cancel(second_id)
      third_id = SecureRandom.uuid
      expect(store.create(request_id: third_id, text: 'Third question', preview_session_id: session_token, policy_revision: 3))
        .to include(turn_id: third_id, status: 'queued')
      store.cancel(third_id)
      redis.del("plugent:test_chat:90:91:#{second_id}", "plugent:test_chat:90:91:#{third_id}")
    end

    it 'tracks memory_commit_id privately, commits it atomically, and rotates it on owner resume (F4)', :aggregate_failures do
      memory = Plugent::Assistant::ConversationMemory.new(redis: redis)
      first = store.create(request_id: id, text: 'Handoff question', preview_session_id: nil, policy_revision: 1)
      session_token = first.fetch(:preview_session_id)
      claimed = store.claim(id)
      convo = "preview:#{claimed.fetch(:session_key)}"
      proposal = { expected_version: 0, state: { 'policy_revision' => 1 } }
      expect(store.complete_with_memory(id, claimed, { outcome: 'would_handoff', reason_code: 'owner_handoff', language: 'en' },
                                        memory: memory, memory_proposal: proposal)).to be(true)
      expect(store.show(id)).not_to have_key(:memory_commit_id)
      before_snap = memory.read_snapshot(account_id: 90, session_key: convo, include_commit_id: true)
      expect(before_snap[:commit_id]).to be_present

      expect(store.resume(preview_session_id: session_token, handoff_turn_id: id)).to be(true)
      after_snap = memory.read_snapshot(account_id: 90, session_key: convo, include_commit_id: true)
      expect(after_snap[:version]).to eq(2)
      expect(after_snap[:commit_id]).to be_present
      expect(after_snap[:commit_id]).not_to eq(before_snap[:commit_id])
      expect(memory.invalidate_if_current(account_id: 90, session_key: convo, commit_id: before_snap[:commit_id])).to be(false)
    end

    it 'maps PostgreSQL coordinator lock errors cleanly in resume and cancel without leaking locks (F9)', :aggregate_failures do
      allow(Plugent::Assistant::PreviewSessionCoordinator).to receive(:with_preview_session_lock).and_raise(PG::LockNotAvailable, 'lock timeout')
      first = store.create(request_id: id, text: 'Cancel check', preview_session_id: nil, policy_revision: 1)
      expect { store.cancel(id) }.to raise_error(Plugent::RequestError) do |err|
        expect(err.status).to eq(:service_unavailable)
        expect(err.code).to eq('preview_unavailable')
      end
      expect { store.resume(preview_session_id: first.fetch(:preview_session_id), handoff_turn_id: id) }
        .to raise_error(Plugent::RequestError) do |err|
        expect(err.status).to eq(:service_unavailable)
        expect(err.code).to eq('preview_unavailable')
      end
    end
  end
end
