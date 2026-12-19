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

  it 'commits versioned context atomically, rejects stale versions, and filters prior policy revisions', :aggregate_failures do
    snap0 = memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 1)
    expect(snap0).to eq(version: 0, history: [], state: {})

    first = memory.commit_proposal(
      account_id: 101, session_key: session_a, expected_version: 0,
      proposal: {
        user_message: 'black ta?', assistant_message: 'Midnight Panjabi Black L — available',
        state: {
          'selected_item' => { 'id' => 9, 'name' => 'Midnight Panjabi', 'sku' => 'PNJ-01' },
          'selected_variant' => { 'id' => 4, 'item_id' => 9, 'options' => { 'color' => 'Black', 'size' => 'L' } },
          'language' => 'banglish',
          'policy_revision' => 1
        }
      }
    )
    expect(first).to eq(committed: true, version: 1)

    stale = memory.commit_proposal(
      account_id: 101, session_key: session_a, expected_version: 0,
      proposal: { user_message: 'stale', assistant_message: 'stale reply', state: { 'language' => 'en' } }
    )
    expect(stale).to eq(committed: false, version: nil)

    snap1 = memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 1)
    expect(snap1[:version]).to eq(1)
    expect(snap1[:history].size).to eq(2)
    expect(snap1[:state].dig('selected_variant', 'id')).to eq(4)

    next_policy = memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 2)
    expect(next_policy).to eq(version: 1, history: [], state: {})
    expect(memory.read_snapshot(account_id: 202, session_key: session_a, policy_revision: 1)[:state]).to be_empty
  end

  it 'purges revision 1 messages atomically and never restores them across consecutive revision 2 turns', :aggregate_failures do
    memory.commit_proposal(
      account_id: 101, session_key: session_a, expected_version: 0,
      proposal: { user_message: 'rev1 secret prompt', assistant_message: 'rev1 old reply', state: { 'policy_revision' => 1 } }
    )
    expect(memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 2)[:history]).to be_empty

    memory.commit_proposal(
      account_id: 101, session_key: session_a, expected_version: 1,
      proposal: { user_message: 'rev2 turn 1', assistant_message: 'rev2 reply 1', state: { 'policy_revision' => 2 } }
    )
    after_first_rev2 = memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 2)
    expect(after_first_rev2[:history]).to eq([
                                               { role: 'user', content: 'rev2 turn 1' },
                                               { role: 'assistant', content: 'rev2 reply 1' }
                                             ])

    memory.commit_proposal(
      account_id: 101, session_key: session_a, expected_version: 2,
      proposal: { user_message: 'rev2 turn 2', assistant_message: 'rev2 reply 2', state: { 'policy_revision' => 2 } }
    )
    after_second_rev2 = memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 2)
    expect(after_second_rev2[:history].pluck(:content)).to eq(['rev2 turn 1', 'rev2 reply 1', 'rev2 turn 2', 'rev2 reply 2'])
    expect(memory.read(account_id: 101, session_key: session_a).pluck(:content)).not_to include('rev1 secret prompt', 'rev1 old reply')
  end

  it 'excludes untagged legacy history from revision-aware reads and purges it on first revision-tagged commit', :aggregate_failures do
    memory.append(account_id: 101, session_key: session_a, user_message: 'legacy user', assistant_message: 'legacy reply')

    expect(memory.read(account_id: 101, session_key: session_a).pluck(:content)).to eq(['legacy user', 'legacy reply'])
    expect(memory.read_snapshot(account_id: 101, session_key: session_a)[:history].pluck(:content)).to eq(['legacy user', 'legacy reply'])
    expect(memory.read(account_id: 101, session_key: session_a, policy_revision: 2)).to be_empty
    expect(memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 2)).to eq(version: 0, history: [], state: {})

    commit = memory.commit_proposal(
      account_id: 101, session_key: session_a, expected_version: 0,
      proposal: { user_message: 'rev2 first', assistant_message: 'rev2 reply', state: { 'policy_revision' => 2 } }
    )
    expect(commit).to eq(committed: true, version: 1)

    expect(memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 2)[:history].pluck(:content))
      .to eq(['rev2 first', 'rev2 reply'])
    expect(memory.read(account_id: 101, session_key: session_a).pluck(:content)).to eq(['rev2 first', 'rev2 reply'])

    memory.commit_proposal(
      account_id: 101, session_key: session_a, expected_version: 1,
      proposal: { user_message: 'rev3 first', assistant_message: 'rev3 reply', state: { 'policy_revision' => 3 } }
    )
    expect(memory.read_snapshot(account_id: 101, session_key: session_a, policy_revision: 3)[:history].pluck(:content))
      .to eq(['rev3 first', 'rev3 reply'])
    expect(memory.read(account_id: 101, session_key: session_a).pluck(:content)).to eq(['rev3 first', 'rev3 reply'])
  end

  it 'invalidates memory atomically only when commit_id matches (F4)', :aggregate_failures do
    state_a = { 'policy_revision' => 1, 'selected_item' => { 'id' => 10, 'name' => 'Nila' } }
    state_b = { 'policy_revision' => 1, 'selected_item' => { 'id' => 20, 'name' => 'Megh' } }
    memory.commit_proposal(account_id: 101, session_key: session_a, expected_version: 0,
                           proposal: { user_message: 'turn A', assistant_message: 'reply A', state: state_a })
    snap_a = memory.read_snapshot(account_id: 101, session_key: session_a, include_commit_id: true)
    expect(snap_a[:commit_id]).to be_present
    expect(memory.read_snapshot(account_id: 101, session_key: session_a).keys).to contain_exactly(:version, :history, :state)

    memory.commit_proposal(account_id: 101, session_key: session_a, expected_version: 1,
                           proposal: { user_message: 'turn B', assistant_message: 'reply B', state: state_b })
    snap_b = memory.read_snapshot(account_id: 101, session_key: session_a, include_commit_id: true)
    expect(snap_b[:commit_id]).not_to eq(snap_a[:commit_id])

    expect(memory.invalidate_if_current(account_id: 101, session_key: session_a, commit_id: snap_a[:commit_id])).to be(false)
    expect(memory.invalidate_if_current(account_id: 101, session_key: session_a, commit_id: nil)).to be(false)
    expect(memory.read_snapshot(account_id: 101, session_key: session_a)[:history].size).to eq(4)
    expect(memory.read_snapshot(account_id: 101, session_key: session_a)[:state].dig('selected_item', 'id')).to eq(20)

    expect(memory.invalidate_if_current(account_id: 101, session_key: session_a, commit_id: snap_b[:commit_id])).to be(true)
    expect(memory.read_snapshot(account_id: 101, session_key: session_a)).to eq(version: 0, history: [], state: {})

    memory.commit_proposal(account_id: 101, session_key: session_a, expected_version: 0,
                           proposal: { user_message: 'turn C', assistant_message: 'reply C', state: state_a })
    expect(memory.invalidate_if_current(account_id: 101, session_key: session_a, commit_id: snap_a[:commit_id])).to be(false)
    expect(memory.read_snapshot(account_id: 101, session_key: session_a)[:version]).to eq(1)

    legacy_session = "preview:#{SecureRandom.uuid}"
    redis.set(memory.context_key(101, legacy_session), JSON.generate(version: 1, state: state_a), ex: 60)
    expect(memory.invalidate_if_current(account_id: 101, session_key: legacy_session, commit_id: nil)).to be(true)
    expect(memory.read_snapshot(account_id: 101, session_key: legacy_session)).to eq(version: 0, history: [], state: {})
  end
end
