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
    redis.del(store.send(:key, id))
  end

  it 'removes expired and suppressed proposal details on replay' do
    payload = { outcome: 'answer', sources: [{ kind: 'catalogue_item', id: 19 }],
                evidence_dependencies: [{ kind: 'publication_version', version: 7 }],
                quote_preview: { state: 'ready', expires_at: 2.minutes.from_now.to_i, total_bdt: '204.00' } }
    store.complete(id, row, payload)
    expect(store.show(id)).to include(publication_version: 7, quote_preview: payload[:quote_preview])
    hidden = store.show(id) { |record| record.merge(Plugent::Assistant::PreviewPolicy::SUPPRESSED) }
    expect(hidden.keys).not_to include(:quote_preview, :publication_version)
    travel 3.minutes do
      expect(store.show(id)[:quote_preview]).to eq(state: 'expired')
    end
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
    redis.del(store.send(:key, replacement_id)) if replacement_id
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
    let(:key) { store.send(:key, id) }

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
      redis.del(store.send(:key, second_id), store.send(:key, third_id))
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
  it 'uses only the adjacent completed preview in the same session and discards cancelled references' do
    payload = { outcome: 'answer', reason_code: 'agentic_model_text', reply_text: 'Second then first',
                sources: [], evidence_dependencies: [{ kind: 'publication_version', version: 7 }] }
    expect(store.complete(id, row, payload)).to be_truthy
    upcoming = row.merge(sequence: row[:sequence] + 1)
    expect(store.previous_preview(upcoming)).to eq(version: 7, exchanges: [{ user: 'Staff please', assistant: 'Second then first' }])
    expect(store.previous_preview(upcoming.merge(sequence: row[:sequence] + 2))).to be_nil
    expect(store.previous_preview(upcoming.merge(policy_revision: 8))).to be_nil
    expect(store.previous_preview(upcoming.merge(session_key: SecureRandom.uuid))).to be_nil
    expect(store.previous_preview(upcoming.merge(expected_generation: -1))).to be_nil
    expect(memory.read_snapshot(account_id: 90, session_key: session, policy_revision: 3)[:history]).to be_empty
    store.cancel(id)
    expect(store.previous_preview(upcoming)).to be_nil
  end


  it 'retains bounded, sanitized whole exchanges across extra dependencies without accepting memory' do
    allow(Plugent::Assistant::PreviewMode).to receive(:engine).and_return('agentic')
    current = row
    before_snapshot = memory.read_snapshot(account_id: 90, session_key: session, policy_revision: 3)
    8.times do |index|
      payload = { outcome: 'answer', reason_code: 'agentic_model_text', reply_text: "Choice #{index} person@example.invalid",
                  sources: [], evidence_dependencies: [{ kind: 'publication_version', version: 7 }, { kind: 'delivery_policy_absent' }] }
      expect(store.complete(current[:turn_id], current, payload)).to be_truthy
      expect(store.show(current[:turn_id])).not_to have_key(:preview_text)
      next_id = SecureRandom.uuid
      store.create(request_id: next_id, preview_session_id: current[:preview_session_id], text: "Preference #{index}", policy_revision: 3)
      current = store.claim(next_id)
    end
    history = store.previous_preview(current).fetch(:exchanges)
    expect(history.size).to eq(6)
    expect(history.first).to eq(user: 'Preference 1', assistant: 'Choice 2 [omitted]')
    expect(history.last).to eq(user: 'Preference 6', assistant: 'Choice 7 [omitted]')
    expect(memory.read_snapshot(account_id: 90, session_key: session, policy_revision: 3)).to eq(before_snapshot)
  end


  it 'retains only buyer context across an interrupted generation and breaks continuity at cancellation' do
    allow(Plugent::Assistant::PreviewMode).to receive(:engine).and_return('agentic')
    failed = { outcome: 'safe_fallback', reason_code: 'output_truncated', reply_text: 'Never include this fallback', trace: { rounds: 2 } }
    expect(store.complete(id, row, failed)).to be_truthy
    next_row = row.merge(sequence: row[:sequence] + 1)
    expect(store.previous_preview(next_row)).to eq(version: nil, exchanges: [{ user: 'Staff please' }])
    expect(store.show(id).to_json).not_to include('Staff please')
    store.cancel(id)
    expect(store.previous_preview(next_row)).to be_nil
  end

end
