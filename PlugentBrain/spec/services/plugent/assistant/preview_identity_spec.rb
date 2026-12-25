# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::PreviewIdentity do
  let(:shop) { create(:account) }
  let(:admin) { create(:user, account: shop, role: :administrator) }
  let(:other) { create(:user, account: shop, role: :administrator) }
  let(:identity) { described_class.new(account_id: shop.id, actor_id: admin.id) }
  let(:store) { Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: admin.id) }
  let(:second) { Plugent::Assistant::PreviewTurns.new(account_id: shop.id, actor_id: other.id) }
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:id) { SecureRandom.uuid }
  let(:keys) { Plugent::Assistant::PreviewKeys.new(account_id: shop.id, actor_id: admin.id) }

  let(:submitted) { [] }

  after do
    submitted.each { |target, request_id| redis.del(target.send(:key, request_id)) }
  end

  def submit(target, text: 'Second colour?', session: nil, request_id: id)
    submitted << [target, request_id]
    target.create(request_id: request_id, text: text, preview_session_id: session)
  end

  it 'requires a current administrator even after a previously successful check' do
    expect(identity).to be_frozen
    expect(identity.authorized?).to be(true)
    admin.account_users.find_by!(account: shop).update!(role: :agent)
    expect(identity.authorized?).to be(false)
  end

  it 'isolates two admins reusing a client id and keeps the internal turn ID private' do
    first = submit(store)
    second_turn = submit(second, text: 'Different buyer')
    expect(submit(store)).to eq(first)
    expect(first).not_to have_key(:server_turn_id)
    expect(first[:preview_session_id]).not_to eq(second_turn[:preview_session_id])
    expect { submit(second, session: first[:preview_session_id]) }.to raise_error(Plugent::RequestError)
    a = store.claim(id)
    b = second.claim(id)
    expect(a[:server_turn_id]).to match(Plugent::Assistant::PreviewTurns::UUID)
    expect([id, a[:server_turn_id], b[:server_turn_id]].uniq.size).to eq(3)
    expect(a[:session_key]).not_to eq(b[:session_key])
  end

  it 'rejects a queued worker with a different server id without consuming the valid claim' do
    submit(store)
    expect(store.claim(id, server_turn_id: SecureRandom.uuid)).to be_nil
    expect(store.claim(id)).to include(text: 'Second colour?')
  end

  it 'fails closed after signing key rotation on show, continuation, replay and claim' do
    first = submit(store)
    rotated = ActiveSupport::MessageVerifier.new(SecureRandom.hex(32))
    allow(Rails.application).to receive(:message_verifier).and_call_original
    allow(Rails.application).to receive(:message_verifier).with('plugent_test_chat').and_return(rotated)
    expect { store.show(id) }.to raise_error(Plugent::RequestError)
    expect { submit(store, session: first[:preview_session_id]) }.to raise_error(Plugent::RequestError)
    expect { submit(store) }.to raise_error(Plugent::RequestError)
    expect(store.claim(id)).to be_nil
  end

  it 'keeps the old namespace inaccessible and preserves a cancellation fence' do
    legacy = "plugent:test_chat:#{shop.id}:#{admin.id}:#{id}"
    redis.set(legacy, '{"status":"cancelled"}', ex: 20)
    expect { store.show(id) }.to raise_error(Plugent::RequestError)
    expect { submit(store) }.to raise_error(Plugent::RequestError)
    expect(store.claim(id)).to be_nil
    expect(redis.get(keys.turn(id))).to be_nil
  ensure
    redis.del(legacy)
  end

  it 'keeps the cancellation response stable and fences reuse even if the row disappears' do
    submit(store)
    store.cancel(id)
    expect { submit(store) }.to raise_error(Plugent::RequestError) { |error| expect(error.status).to eq(:not_found) }
    redis.del(keys.turn(id))
    expect { submit(store) }.to raise_error(Plugent::RequestError)
    expect(store.claim(id)).to be_nil
  end

  it 'refuses dispatch and late completion after losing the active key' do
    submit(store)
    row = store.claim(id)
    redis.del(keys.active(row.fetch(:session_key)))
    expect(store.current_claim?(id, row.fetch(:claim_token))).to be(false)
    expect(store.complete(id, row, { reply_text: 'late answer' })).to be_falsey
    expect(store.show(id)).not_to have_key(:reply_text)
  end

  it 'counts an old worker as undrained without reopening a legacy row' do
    control = Plugent::Assistant::LlmControlStore.new
    legacy = "plugent:test_chat:active:#{shop.id}:#{admin.id}:#{id}"
    count = control.active_redis_turn_count(redis: redis)
    redis.set(legacy, id, ex: 30)
    expect(control.active_redis_turn_count(redis: redis)).to eq(count + 1)
  ensure
    redis.del(legacy)
  end

  it 'binds edits to the original digest even when different inputs minimize to identical text' do
    message = 'XL, Banani, 01700-000-000'
    first = submit(store, text: message)
    expect(redis.get(keys.turn(id))).not_to include('01700-000-000')
    expect { submit(store, text: message.sub('000-', '999-')) }.to raise_error(Plugent::RequestError)
    edit = SecureRandom.uuid
    submitted << [store, edit]
    store.create(request_id: edit, text: 'Actually M', preview_session_id: first[:preview_session_id],
                 replacement: { 'turn_id' => id, 'previous_text' => message })
    expect(redis.get(keys.turn(edit))).not_to include('01700-000-000')
    expect(store.claim(edit).fetch(:text)).to include('M')
  end
end
