# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::PreviewTurnJob do
  let(:account_id) { 10 }
  let(:actor) { instance_double(User, id: 20) }
  let(:turn_id) { SecureRandom.uuid }
  let(:session_key) { SecureRandom.uuid }
  let(:store) { instance_double(Plugent::Assistant::PreviewTurns) }
  let(:policy) { instance_double(Plugent::Assistant::PreviewPolicy, revision: 3, eligible?: true, photo_enabled?: true) }
  let(:state) { instance_double(Plugent::Assistant::ConversationState, waiting_reason: nil, apply: { first: true }) }
  let(:budget) { instance_double(Plugent::Assistant::ReplyBudget, rate: nil) }
  let(:context) do
    Plugent::AssistantContext.send(:new, account_id: account_id, shop_name: 'Demo Shop', channel: 'test_chat', actor_type: :owner_preview)
  end
  let(:runtime) { instance_double(Plugent::Assistant::AgentRuntime) }

  before do
    allow(Plugent::Assistant::PreviewTurns).to receive(:new).with(account_id: account_id, actor_id: actor.id).and_return(store)
    allow(User).to receive(:find).with(actor.id).and_return(actor)
    allow(Plugent::Assistant::PreviewPolicy).to receive(:load).with(account_id: account_id, actor: actor).and_return(policy)
    allow(policy).to receive(:present) { |payload, **| payload }
    allow(Plugent::Assistant::ConversationState).to receive(:new).and_return(state)
    allow(Plugent::Assistant::ReplyBudget).to receive(:new).and_return(budget)
    allow(Plugent::AssistantContext).to receive(:for_owner_preview).with(account_id: account_id, actor: actor).and_return(context)
    allow(Plugent::Assistant::AgentRuntime).to receive(:new).with(budget: budget).and_return(runtime)
    allow(store).to receive(:complete)
    allow(store).to receive(:complete_with_memory)
  end

  it 'routes text turns through AgentRuntime with sanitized execution trace and does not call GroundedReply' do
    checker = instance_double(Plugent::Assistant::Agent::EvidenceRechecker)
    allow(Plugent::Assistant::Agent::EvidenceRechecker).to receive(:new).and_return(checker)
    expect(checker).to receive(:admit).with(context: context, sources: [include(id: 1)], dependencies: []).and_yield.and_return(true)
    row = { turn_id: turn_id, server_turn_id: turn_id, session_key: session_key, text: 'Show cotton panjabi', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    expect(Plugent::Assistant::GroundedReply).not_to receive(:new)
    proposal = { expected_version: 0, user_message: 'Show cotton panjabi', assistant_message: 'We have Black Cotton Panjabi for ৳1850.',
                 state: { 'language' => 'en', 'policy_revision' => 3 } }
    allow(runtime).to receive(:call).with(
      context: context, session_key: "preview:#{session_key}", message: 'Show cotton panjabi',
      persist: false, policy_revision: 3, turn_id: turn_id
    ).and_return(
      outcome: 'answer', reason_code: 'agent_answer', language: 'en',
      reply_text: 'We have Black Cotton Panjabi for ৳1850.',
      sources: [{ id: 1, kind: 'catalogue_item', label: 'Black Cotton Panjabi', revision: 1, fields_used: %w[name price] }],
      handoff: nil,
      memory_proposal: proposal,
      trace: {
        provider: 'groq', model: 'openai/gpt-oss-20b', rounds: 2, tool_calls: 1, duration_ms: 320,
        events: [{ type: 'tool_call', round: 1, tool: 'search_catalogue', arguments: { 'query' => 'cotton panjabi' },
                   status: 'ok', result_summary: 'items=1', duration_ms: 12, private_reasoning: 'must_be_stripped' }]
      }
    )

    described_class.new.perform(account_id, actor.id, turn_id, turn_id)

    expect(store).to have_received(:complete_with_memory).with(
      turn_id,
      row,
      hash_including(
        outcome: 'answer',
        reason_code: 'agent_answer',
        reply_text: 'We have Black Cotton Panjabi for ৳1850.',
        trace: hash_including(
          provider: 'groq',
          model: 'openai/gpt-oss-20b',
          tool_calls: 1,
          events: [hash_excluding(:private_reasoning, :arguments, :result_summary, :error)]
        )
      ),
      memory: instance_of(Plugent::Assistant::ConversationMemory),
      memory_proposal: proposal
    )
  end

  it 'does not apply a handoff when the final policy check suppresses it' do
    row = { turn_id: turn_id, server_turn_id: turn_id, session_key: session_key, text: 'Staff please', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    allow(runtime).to receive(:call).and_return(
      outcome: 'would_handoff', reason_code: 'human', language: 'en', memory_proposal: { expected_version: 0, state: {} }
    )
    allow(policy).to receive(:present).and_return(Plugent::Assistant::PreviewPolicy::SUPPRESSED)

    described_class.new.perform(account_id, actor.id, turn_id, turn_id)

    expect(state).not_to have_received(:apply)
    expect(store).not_to have_received(:complete_with_memory)
    expect(store).to have_received(:complete).with(turn_id, row, Plugent::Assistant::PreviewPolicy::SUPPRESSED)
  end

  it 'suppresses turns when the assistant setting is disabled' do
    row = { turn_id: turn_id, server_turn_id: turn_id, session_key: session_key, text: 'Hello', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    allow(policy).to receive(:eligible?).with(3).and_return(false)

    described_class.new.perform(account_id, actor.id, turn_id, turn_id)

    expect(runtime).not_to have_received(:call) if RSpec::Mocks.space.proxy_for(runtime).method_double_if_exists_for_message(:call)
    expect(store).to have_received(:complete).with(turn_id, row, Plugent::Assistant::PreviewPolicy::SUPPRESSED)
  end

  it 'keeps photo matching independent via PhotoMatches for photo turns' do
    row = { turn_id: turn_id, server_turn_id: turn_id, session_key: session_key, text: '', photo: true, policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: { text: 'Find this', bytes: 'binary-img' })
    grounded = instance_double(Plugent::Assistant::GroundedReply)
    photo_matches = instance_double(Plugent::Assistant::PhotoMatches)
    allow(Plugent::Assistant::GroundedReply).to receive(:new).and_return(grounded)
    allow(Plugent::Assistant::PhotoMatches).to receive(:new).and_return(photo_matches)
    allow(photo_matches).to receive(:call).and_return(
      outcome: 'answer', reason_code: 'photo_candidates', reply_text: 'Found possible matches.', sources: [], cards: [{ id: 1 }]
    )
    allow(grounded).to receive(:call) do |**_, &block|
      photo_res = block.call('en')
      photo_res.merge(language: 'en', handoff: nil)
    end

    described_class.new.perform(account_id, actor.id, turn_id, turn_id)

    expect(store).to have_received(:complete).with(
      turn_id, row, hash_including(outcome: 'answer', reason_code: 'photo_candidates', cards: [{ id: 1 }], trace: nil)
    )
  end

  it 'fails safely without exposing secrets or stack traces on unexpected errors' do
    row = { turn_id: turn_id, server_turn_id: turn_id, session_key: session_key, text: 'Price?', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    allow(runtime).to receive(:call).and_raise(RuntimeError, 'secret_groq_key_leak')

    described_class.new.perform(account_id, actor.id, turn_id, turn_id)

    expect(store).to have_received(:complete).with(turn_id, row, { reason_code: 'preview_unavailable' }, status: 'failed')
  end

  it 'discards proposed history when policy suppresses the turn before completion' do
    row = { turn_id: turn_id, server_turn_id: turn_id, session_key: session_key, text: 'Price?', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    proposal = { expected_version: 0, user_message: 'Price?', assistant_message: '৳1900', state: { 'language' => 'en' } }
    allow(runtime).to receive(:call).and_return(
      outcome: 'answer', reason_code: 'agent_answer', language: 'en', reply_text: '৳1900',
      sources: [], handoff: nil, memory_proposal: proposal, trace: nil
    )
    allow(policy).to receive(:present).and_return(Plugent::Assistant::PreviewPolicy::SUPPRESSED)

    described_class.new.perform(account_id, actor.id, turn_id, turn_id)

    expect(store).not_to have_received(:complete_with_memory)
    expect(store).to have_received(:complete).with(turn_id, row, Plugent::Assistant::PreviewPolicy::SUPPRESSED)
  end

  describe 'real Redis atomic turn completion and accepted memory guards' do
    before { allow(Plugent::Assistant::PreviewTurns).to receive(:new).and_call_original }

    it 'blocks cancelled, duplicate, and stale concurrent completions from altering accepted history', :aggregate_failures do
      redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
      real_memory = Plugent::Assistant::ConversationMemory.new(redis: redis, ttl: 60, max_messages: 6)
      real_store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor.id, redis: redis)
      sid = Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor.id).new_session
      token = Rails.application.message_verifier('plugent_test_chat').generate([account_id, actor.id, sid], expires_in: 60)
      t1, t2, t3 = Array.new(3) { SecureRandom.uuid }

      real_store.create(request_id: t1, preview_session_id: token, text: 'Cancel me', policy_revision: 1)
      claimed1 = real_store.claim(t1)
      real_store.cancel(t1)
      cancelled = { expected_version: 0, user_message: 'Cancel me', assistant_message: 'Never', state: { 'language' => 'en' } }
      expect(real_store.complete_with_memory(t1, claimed1, { outcome: 'answer', reply_text: 'Never' },
                                             memory: real_memory, memory_proposal: cancelled)).to be(false)
      expect(real_memory.read(account_id: account_id, session_key: "preview:#{sid}")).to be_empty

      real_store.create(request_id: t2, preview_session_id: token, text: 'White one', policy_revision: 1)
      c2 = real_store.claim(t2)
      prop2 = { expected_version: 0, user_message: 'White one', assistant_message: 'White Panjabi — ৳1800.00',
                state: { 'selected_item' => { 'id' => 2, 'name' => 'White Panjabi' }, 'language' => 'en', 'policy_revision' => 1 } }
      expect(real_store.complete_with_memory(t2, c2, { outcome: 'answer', reply_text: 'White Panjabi — ৳1800.00' },
                                             memory: real_memory, memory_proposal: prop2)).to be(true)
      expect(real_store.complete_with_memory(t2, c2, { outcome: 'answer', reply_text: 'Duplicate' },
                                             memory: real_memory, memory_proposal: prop2)).to be(false)

      real_store.create(request_id: t3, preview_session_id: token, text: 'Late black', policy_revision: 1)
      c3 = real_store.claim(t3)
      prop3 = { expected_version: 0, user_message: 'Late black', assistant_message: 'Black Panjabi',
                state: { 'selected_item' => { 'id' => 1, 'name' => 'Black Panjabi' }, 'language' => 'en', 'policy_revision' => 1 } }
      real_store.complete_with_memory(t3, c3, { outcome: 'answer', reply_text: 'Black Panjabi' },
                                      memory: real_memory, memory_proposal: prop3)

      snap = real_memory.read_snapshot(account_id: account_id, session_key: "preview:#{sid}", policy_revision: 1)
      expect(snap[:version]).to eq(1)
      expect(snap[:history].size).to eq(2)
      expect(snap[:state].dig('selected_item', 'id')).to eq(2)
      expect(real_store.show(t3)).to include(outcome: 'suppressed', reason_code: 'stale_context')
    ensure
      real_memory&.clear(account_id: account_id, session_key: "preview:#{sid}")
      [t1, t2, t3].compact.each { |id| redis&.del(Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor.id).turn(id)) }
    end

    it 'never restores revision 1 messages after consecutive accepted turns under policy revision 2', :aggregate_failures do
      redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
      real_memory = Plugent::Assistant::ConversationMemory.new(redis: redis, ttl: 60, max_messages: 6)
      real_store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor.id, redis: redis)
      sid = Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor.id).new_session
      token = Rails.application.message_verifier('plugent_test_chat').generate([account_id, actor.id, sid], expires_in: 60)
      t1, t2, t3 = Array.new(3) { SecureRandom.uuid }

      [
        [t1, 1, 0, 'rev1 msg', 'rev1 ans'],
        [t2, 2, 1, 'rev2 first', 'rev2 ans1'],
        [t3, 2, 2, 'rev2 second', 'rev2 ans2']
      ].each do |tid, rev, ver, user_msg, ans_msg|
        real_store.create(request_id: tid, preview_session_id: token, text: user_msg, policy_revision: rev)
        claimed = real_store.claim(tid)
        prop = { expected_version: ver, user_message: user_msg, assistant_message: ans_msg, state: { 'policy_revision' => rev } }
        expect(real_store.complete_with_memory(tid, claimed, { outcome: 'answer', reply_text: ans_msg },
                                               memory: real_memory, memory_proposal: prop)).to be(true)
      end

      snap = real_memory.read_snapshot(account_id: account_id, session_key: "preview:#{sid}", policy_revision: 2)
      expect(snap[:version]).to eq(3)
      expect(snap[:history].pluck(:content)).to eq(['rev2 first', 'rev2 ans1', 'rev2 second', 'rev2 ans2'])
      expect(real_memory.read(account_id: account_id, session_key: "preview:#{sid}").pluck(:content)).not_to include('rev1 msg', 'rev1 ans')
    ensure
      real_memory&.clear(account_id: account_id, session_key: "preview:#{sid}")
      [t1, t2, t3].compact.each { |id| redis&.del(Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor.id).turn(id)) }
    end

    it 'transitions legacy untagged Redis sessions cleanly and enforces account/session isolation and rejected-turn safety', :aggregate_failures do
      redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
      real_memory = Plugent::Assistant::ConversationMemory.new(redis: redis, ttl: 60, max_messages: 6)
      real_store = Plugent::Assistant::PreviewTurns.new(account_id: account_id, actor_id: actor.id, redis: redis)
      sid = Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor.id).new_session
      other_sid = SecureRandom.uuid
      token = Rails.application.message_verifier('plugent_test_chat').generate([account_id, actor.id, sid], expires_in: 60)
      t1, t2 = Array.new(2) { SecureRandom.uuid }

      real_memory.append(account_id: account_id, session_key: "preview:#{sid}", user_message: 'legacy q', assistant_message: 'legacy a')
      expect(real_memory.read_snapshot(account_id: account_id, session_key: "preview:#{sid}", policy_revision: 2)[:history]).to be_empty

      real_store.create(request_id: t1, preview_session_id: token, text: 'rev2 q1', policy_revision: 2)
      c1 = real_store.claim(t1)
      prop1 = { expected_version: 0, user_message: 'rev2 q1', assistant_message: 'rev2 a1', state: { 'policy_revision' => 2 } }
      expect(real_store.complete_with_memory(t1, c1, { outcome: 'answer', reply_text: 'rev2 a1' },
                                             memory: real_memory, memory_proposal: prop1)).to be(true)

      expect(real_memory.read_snapshot(account_id: account_id, session_key: "preview:#{sid}", policy_revision: 2)[:history].pluck(:content))
        .to eq(['rev2 q1', 'rev2 a1'])
      expect(real_memory.read(account_id: account_id, session_key: "preview:#{sid}").pluck(:content)).to eq(['rev2 q1', 'rev2 a1'])
      expect(real_memory.read_snapshot(account_id: account_id + 1, session_key: "preview:#{sid}", policy_revision: 2)[:history]).to be_empty
      expect(real_memory.read_snapshot(account_id: account_id, session_key: "preview:#{other_sid}", policy_revision: 2)[:history]).to be_empty

      real_store.create(request_id: t2, preview_session_id: token, text: 'unclaimed q', policy_revision: 2)
      rejected = { expected_version: 1, user_message: 'unclaimed q', assistant_message: 'should not commit', state: { 'policy_revision' => 2 } }
      expect(real_store.complete_with_memory(t2, { turn_id: t2, session_key: sid }, { outcome: 'answer', reply_text: 'should not commit' },
                                             memory: real_memory, memory_proposal: rejected)).to be(false)
      expect(real_memory.read_snapshot(account_id: account_id, session_key: "preview:#{sid}", policy_revision: 2)[:history].pluck(:content))
        .to eq(['rev2 q1', 'rev2 a1'])
    ensure
      real_memory&.clear(account_id: account_id, session_key: "preview:#{sid}")
      real_memory&.clear(account_id: account_id, session_key: "preview:#{other_sid}")
      [t1, t2].compact.each { |id| redis&.del(Plugent::Assistant::PreviewKeys.new(account_id: account_id, actor_id: actor.id).turn(id)) }
    end

    def clarify_item_provider
      provider = instance_double(Plugent::Assistant::ProviderRouter, configured?: true, supports_tools?: true, model: 'scripted')
      allow(provider).to receive(:complete) do |_req, &reserve|
        reserve.call(BigDecimal(100))
        Plugent::Assistant::ProviderContract::Response.new(
          content: '{"mode":"clarify","question":"item","text":"কোন পণ্য সম্পর্কে জানতে চান?"}', tool_calls: [], finish_reason: 'stop',
          usage: { input_tokens: 10, output_tokens: 5, thinking_tokens: 0 },
          provider: 'groq', model: 'scripted', model_version: 'scripted', telemetry: { http_status: 200 }
        )
      end
      provider
    end

    def stub_preview_context_and_persona(shop, owner)
      real_context = Plugent::AssistantContext.send(
        :new, account_id: shop.id, shop_name: shop.name, channel: 'test_chat', actor_type: :owner_preview,
              identity: Plugent::Assistant::PreviewIdentity.new(account_id: shop.id, actor_id: owner.id)
      )
      allow(User).to receive(:find).with(owner.id).and_return(owner)
      allow(Plugent::AssistantContext).to receive(:for_owner_preview).with(account_id: shop.id, actor: owner).and_return(real_context)
      allow(Plugent::Assistant::ShopPersona).to receive(:load).with(real_context)
                                                              .and_return(Plugent::Assistant::ShopPersona.new(shop_name: shop.name))
    end

    def stub_clarify_item_runtime(shop, owner, job_store)
      stub_preview_context_and_persona(shop, owner)
      allow(Plugent::Assistant::ConversationState).to receive(:new).and_call_original
      allow(Plugent::Assistant::ReplyBudget).to receive(:new).and_call_original
      allow(Plugent::Assistant::PreviewTurns).to receive(:new).with(account_id: shop.id, actor_id: owner.id).and_return(job_store)
      allow(Plugent::Assistant::AgentRuntime).to(receive(:new).and_wrap_original { |orig, **kw| orig.call(**kw, provider: clarify_item_provider) })
    end

    it 'completes empty-candidate item clarification safely across fresh, expired, and policy-filtered sessions (F8)', :aggregate_failures do
      redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
      real_memory = Plugent::Assistant::ConversationMemory.new(redis: redis, ttl: 60, max_messages: 6)
      shop = FactoryBot.create(:account, name: 'F8 Clarification Shop')
      owner = FactoryBot.create(:user, account: shop, role: :administrator)
      job_store = Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id, redis: redis)
      stub_clarify_item_runtime(shop, owner, job_store)

      sid = Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).new_session
      token = Rails.application.message_verifier('plugent_test_chat').generate([shop.id, owner.id, sid], expires_in: 120)
      real_memory.commit_proposal(
        account_id: shop.id, session_key: "preview:#{sid}", expected_version: 0,
        proposal: { user_message: 'old', assistant_message: 'old', state: { 'policy_revision' => 0 } }
      )
      [0, 1, :expired].each do |step|
        policy_rev = step == :expired ? 1 : step
        real_memory.clear(account_id: shop.id, session_key: "preview:#{sid}") if step == :expired
        allow(Plugent::Assistant::PreviewPolicy).to receive(:load).with(account_id: shop.id, actor: owner).and_return(
          instance_double(Plugent::Assistant::PreviewPolicy, revision: policy_rev, eligible?: true, photo_enabled?: false).tap do |pol|
            allow(pol).to receive(:present) { |payload, **| payload }
          end
        )
        tid = SecureRandom.uuid
        job_store.create(request_id: tid, preview_session_id: token, text: 'ওটার কাপড় কী?', policy_revision: policy_rev)
        described_class.new.perform(shop.id, owner.id, tid, job_store.send(:read, tid).fetch(:server_turn_id))
        expect(job_store.show(tid)).to include(status: 'completed', outcome: 'clarify', reason_code: 'clarify_item', sources: [])
        expect(job_store.show(tid)[:reply_text]).to include('কোন পণ্য')
        redis.del(Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(tid))
      end
      expect(Plugent::Assistant::ConversationState.new(redis: redis).waiting_reason(shop.id, "preview:#{sid}")).to be_nil
      expect(real_memory.read(account_id: shop.id, session_key: "preview:#{sid}", policy_revision: 1)).to be_empty
    ensure
      real_memory&.clear(account_id: shop.id, session_key: "preview:#{sid}") if shop
      date = Time.current.in_time_zone('Asia/Dhaka').to_date
      redis&.del("plugent:reply:rate:#{shop.id}:#{Digest::SHA256.hexdigest("preview-owner:#{owner.id}")}") if shop && owner
      redis&.del("plugent:reply:spend:#{shop.id}:#{date.iso8601}") if shop
    end

    it 'forwards session_lock_key from PreviewTurnJob into AgentRuntime dispatch options (F9)' do
      redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
      shop = FactoryBot.create(:account, name: 'F9 Job Shop')
      owner = FactoryBot.create(:user, account: shop, role: :administrator)
      job_store = Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id, redis: redis)
      tid = SecureRandom.uuid
      created = job_store.create(request_id: tid, preview_session_id: nil, text: 'hello', policy_revision: 0)
      sid = Rails.application.message_verifier('plugent_test_chat').verify(created[:preview_session_id]).last
      expected_key = Plugent::Assistant::PreviewSessionCoordinator.lock_key(account_id: shop.id, actor_id: owner.id, session_key: sid)
      stub_clarify_item_runtime(shop, owner, job_store)
      policy = instance_double(Plugent::Assistant::PreviewPolicy, revision: 0, eligible?: true, photo_enabled?: false)
      allow(policy).to receive(:present) { |payload, **| payload }
      allow(Plugent::Assistant::PreviewPolicy).to receive(:load).with(account_id: shop.id, actor: owner).and_return(policy)
      seen_args = nil
      runtime_double = instance_double(Plugent::Assistant::AgentRuntime)
      allow(Plugent::Assistant::AgentRuntime).to receive(:new).and_return(runtime_double)
      allow(runtime_double).to receive(:call) do |**kwargs|
        seen_args = kwargs
        { outcome: 'clarify', reason_code: 'clarify_item', language: 'en', reply_text: 'Which product?', sources: [] }
      end

      described_class.new.perform(shop.id, owner.id, tid, job_store.send(:read, tid).fetch(:server_turn_id))
      expect(seen_args[:session_lock_key]).to eq(expected_key)
    ensure
      redis&.del(Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(tid)) if shop && owner && tid
      redis&.del("plugent:reply:rate:#{shop.id}:#{Digest::SHA256.hexdigest("preview-owner:#{owner.id}")}") if shop && owner
    end

    it 'passes structured missing_topics from accepted answers to KnowledgeGapCapture without exposing them publicly (F1)', :aggregate_failures do
      redis = Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
      shop = FactoryBot.create(:account, name: 'F1 Gap Shop')
      owner = FactoryBot.create(:user, account: shop, role: :administrator)
      job_store = Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: owner.id, redis: redis)
      stub_clarify_item_runtime(shop, owner, job_store)
      policy = instance_double(Plugent::Assistant::PreviewPolicy, revision: 0, eligible?: true, photo_enabled?: false)
      allow(policy).to receive(:present) { |payload, **| payload }
      allow(Plugent::Assistant::PreviewPolicy).to receive(:load).with(account_id: shop.id, actor: owner).and_return(policy)

      partial = { outcome: 'answer', reason_code: 'agent_answer', language: 'bn',
                  reply_text: 'ডেলিভারি ছাড়া ৳700.00।', missing_topics: ['allergens'], sources: [],
                  memory_proposal: { expected_version: 0, user_message: 'u', assistant_message: 'a', state: { 'policy_revision' => 0 } } }
      allow(Plugent::Assistant::AgentRuntime).to receive(:new).and_return(instance_double(Plugent::Assistant::AgentRuntime, call: partial))
      allow(Plugent::KnowledgeGapCapture).to receive(:record)

      t1 = SecureRandom.uuid
      job_store.create(request_id: t1, preview_session_id: nil, text: '২টা রাইস বক্স? বাদাম আছে?', policy_revision: 0)
      described_class.new.perform(shop.id, owner.id, t1, job_store.send(:read, t1).fetch(:server_turn_id))
      expect(job_store.show(t1)).not_to have_key(:missing_topics)
      expect(Plugent::KnowledgeGapCapture).to have_received(:record).with(
        account_id: shop.id, actor: owner, message: '২টা রাইস বক্স? বাদাম আছে?',
        reason: 'agent_answer', missing_topics: ['allergens']
      )
    ensure
      if shop && owner
        redis&.del(Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: owner.id).turn(t1))
        redis&.del("plugent:reply:rate:#{shop.id}:#{Digest::SHA256.hexdigest("preview-owner:#{owner.id}")}")
      end
    end
  end
end
