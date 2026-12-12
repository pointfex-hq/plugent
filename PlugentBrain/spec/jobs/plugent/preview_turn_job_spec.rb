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
  end

  it 'routes text turns through AgentRuntime with sanitized execution trace and does not call GroundedReply' do
    row = { turn_id: turn_id, session_key: session_key, text: 'Show cotton panjabi', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    expect(Plugent::Assistant::GroundedReply).not_to receive(:new)
    allow(runtime).to receive(:call).with(
      context: context, session_key: "preview:#{session_key}", message: 'Show cotton panjabi'
    ).and_return(
      outcome: 'answer', reason_code: 'agent_answer', language: 'en',
      reply_text: 'We have Black Cotton Panjabi for ৳1850.',
      sources: [{ id: 1, kind: 'catalogue_item', label: 'Black Cotton Panjabi', revision: 1, fields_used: %w[name price] }],
      handoff: nil,
      trace: {
        provider: 'groq', model: 'openai/gpt-oss-20b', rounds: 2, tool_calls: 1, duration_ms: 320,
        events: [{ type: 'tool_call', round: 1, tool: 'search_catalogue', arguments: { 'query' => 'cotton panjabi' },
                   status: 'ok', result_summary: 'items=1', duration_ms: 12, private_reasoning: 'must_be_stripped' }]
      }
    )

    described_class.new.perform(account_id, actor.id, turn_id)

    expect(store).to have_received(:complete).with(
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
          events: [hash_excluding(:private_reasoning)]
        )
      )
    )
  end

  it 'suppresses turns when the assistant setting is disabled' do
    row = { turn_id: turn_id, session_key: session_key, text: 'Hello', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    allow(policy).to receive(:eligible?).with(3).and_return(false)

    described_class.new.perform(account_id, actor.id, turn_id)

    expect(runtime).not_to have_received(:call) if RSpec::Mocks.space.proxy_for(runtime).method_double_if_exists_for_message(:call)
    expect(store).to have_received(:complete).with(turn_id, row, Plugent::Assistant::PreviewPolicy::SUPPRESSED)
  end

  it 'keeps photo matching independent via PhotoMatches for photo turns' do
    row = { turn_id: turn_id, session_key: session_key, text: '', photo: true, policy_revision: 3 }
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

    described_class.new.perform(account_id, actor.id, turn_id)

    expect(store).to have_received(:complete).with(
      turn_id, row, hash_including(outcome: 'answer', reason_code: 'photo_candidates', cards: [{ id: 1 }], trace: nil)
    )
  end

  it 'fails safely without exposing secrets or stack traces on unexpected errors' do
    row = { turn_id: turn_id, session_key: session_key, text: 'Price?', policy_revision: 3 }
    allow(store).to receive_messages(claim: row, take_photo: nil)
    allow(runtime).to receive(:call).and_raise(RuntimeError, 'secret_groq_key_leak')

    described_class.new.perform(account_id, actor.id, turn_id)

    expect(store).to have_received(:complete).with(turn_id, row, { reason_code: 'preview_unavailable' }, status: 'failed')
  end
end
