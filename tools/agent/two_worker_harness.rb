# frozen_string_literal: true

require_relative 'fixtures'
require_relative 'checks'
@failures = []
@groups = 0
def api(method, path, body = {}, expected = nil)
  @client.send(method, "/api/v1/accounts/#{@id}/plugent/#{path}", params: body, headers: @own.create_new_auth_token, as: :json)
  st=@client.response.status
  x=JSON.parse(@client.response.body) rescue {}
  raise "#{path} #{st} #{x['error']&.to_s&.slice(0, 90)}" unless expected ? st==expected : st.between?(200, 299)

  x['data']||x
end

def waitkey(k)
  Timeout.timeout(15) { sleep 0.03 until R.get(k) }
end

def show(id, mode = 'poll', replay: nil)
  x=replay ? api(:post, 'test_chat/turns', replay) : api(:get, "test_chat/turns/#{id}")
  row=@store.send(:read, id)
  snap=A::ConversationMemory.new.read_snapshot(account_id: @id, session_key: "preview:#{row[:session_key]}", policy_revision: row[:policy_revision])
  state = snap[:state]
  result = {
    outcome: x['outcome'], language: x['language'], budget: state['budget'], pending: state['pending_clarification'],
    context: state.slice('language', 'quantity', 'delivery_location', 'pending_clarification', 'budget', 'selected_item', 'selected_variant'),
    input: @inputs&.fetch(id, nil), input_order: @inputs&.keys&.index(id)&.succ, case: mode, id: id[0, 6], status: x['status'], reason: x['reason_code'], reply: x['reply_text'],
    sources: Array(x['sources']).map { |source| [source['kind'], source['revision']] },
    version: snap[:version], history: snap[:history].length, item: state.dig('selected_item', 'sku'),
    variant: state.dig('selected_variant', 'options'), quantity: state['quantity'], location: state['delivery_location'],
    ledger: ledger(id), events: R.lrange("ev#{id}", 0, -1).map { |v| JSON.parse(v) }
  }
  puts result.to_json
  @results << result
end

def turn(mode, text, hold: nil, prior: nil, missing: false)
  id=SecureRandom.uuid
  (@inputs ||= {})[id] = text
  body={ text: text, request_id: id, preview_session_id: @session }.compact
  body[:replacement]={ turn_id: prior[:request_id], previous_text: prior[:text] } if prior
  R.set("cfg#{id}", { mode: mode, hold: hold, food: @simple.id, item: @item.id, xl: @xl.id, missing: missing }.to_json)
  Plugent::PreviewTurnJob.queue_as(prior ? :diag2 : :diag1)
  t=api(:post, 'test_chat/turns', body)
  (@server_ids ||= {})[id] = @store.send(:read, id).fetch(:server_turn_id)
  @session=t['preview_session_id']
  waitkey("#{hold ? 'ready' : 'done'}#{id}")
  show(id, mode) unless hold
  body
end

def race(mode, hold, missing = false)
  seed
  a=turn('old', "Nila black\nL er dam?", hold: hold, missing: missing)
  id=a[:request_id]
  begin
    turn(mode, "na XL\nSylhet e kal pabo?", prior: a)
  ensure
    R.rpush("release#{id}", 'go')
  end
  waitkey("done#{id}")
  show(id, hold)
  turn('material', 'ওটার কাপড় কী?')
end

def faq(kind)
  seed
  msg='2 Nila Black XL to Sylhet total?'
  first=turn('two', msg)
  params={ kind: 'delivery', title: 'Delivery condition', body: 'Sylhet delivery fee depends on parcel weight. Confirm with owner.',
           review_decision: 'publish' }
  params[:catalogue_item_id]=(kind=='linked' ? @item.id : @simple.id) unless kind=='global'
  api(:post, 'knowledge', params)
  Plugent::ShopContext.with(account_id: @id, actor: @own) {
    puts "FAQ #{kind} eligible=#{Plugent::KnowledgeEntry.eligible_for_assistant(@id).count} revision=#{@setting.reload.revision}"
  }
  show(first[:request_id], 'cached')
  show(first[:request_id], 'replay', replay: first)
  @session=nil
  turn('two', msg)
  @session=nil
  turn('fee', 'Sylhet e delivery charge koto?')
end

def stale(kind)
  seed
  a=turn('detail', 'Nila black XL price?')
  api(:patch, "catalogue/#{@item.id}/variants/#{@xl.id}", { price_bdt: '1650.00', revision: @xl.revision })
  turn('detail', 'Nila black XL price?')
  show(a[:request_id], kind, replay: kind=='replay' ? a : nil) unless kind=='control'
  turn('material', 'ওটার কাপড় কী?')
end

def attempt(label)
  @groups += 1
  @results = []
  puts "RUN #{label}"
  yield
  verify_group(label)
  puts({ group: label, pass: true }.to_json)
rescue => e
  @failures << label
  puts "ERR #{e.class} #{e.backtrace.grep(/harness/).first}"
end
if ARGV.first == 'journeys'
  require_relative 'journeys'
  exit(@failures.empty? ? 0 : 1)
end
if ARGV.first=='crash'
  seed
  phase=ARGV.fetch(1)
  raise unless %w[reserved authorized].include?(phase)

  id=turn('crash', 'Nila XL price?', hold: phase)[:request_id]
  counts=A::AttemptReconciler.new.reconcile(account_ids: [@id], stale_after_seconds: 0)
  R.expire(@store.send(:key, id), 1500)
  Plugent::PreviewTurnJob.set(queue: :diag2).perform_later(@id, @own.id, id, @server_ids.fetch(id))
  waitkey("done#{id}")
  attempts=ledger(id)
  turn=@store.show(id)
  puts({ phase: phase, counts: counts, ledger: attempts, reason: turn[:reason_code] }.to_json)
  raise unless attempts==[[1, phase=='reserved' ? 'cancelled_before_dispatch' : 'unknown']]
  raise unless turn[:reason_code]=='preview_worker_timeout' && R.lrange("ev#{id}", 0, -1).none? { |event| JSON.parse(event).last=='dispatch' }

  exit
end
unless ARGV.include?('--extra-only')
  %w[global linked unrelated].each { |k| attempt("F2 #{k}") { faq(k) } }
  %w[control poll replay].each { |k| attempt("F4 #{k}") { stale(k) } }
  %w[quote both].each { |m| %w[before reserved validated http commit].each { |h| attempt("F3 #{m} #{h}") { race(m, h) } } }
  attempt('F3 unknown') { race('both', 'http', true) }
  attempt('F2 settings') {
    seed
    msg='2 Nila Black XL to Sylhet total?'
    a=turn('two', msg)
    api(:patch, 'settings', { revision: @setting.revision, delivery_fee_outside_dhaka_bdt: '150.00' })
    show(a[:request_id], 'fee edit')
    turn('two', msg)
  }
  attempt('simple') {
    seed
    turn('simple', 'What is the price of SMK-1750?')
    turn('material', 'ওটার কাপড় কী?')
    @session=nil
    turn('offline', 'What is the price of SMK-1750?')
  }
  %w[waiting disableEarly disableGap disableLate].each do |phase|
    attempt(phase) {
      seed
      t=turn('detail', 'Nila black XL price?', hold: phase=='disableEarly' ? 'http' : phase=='disableLate' ? nil : 'commit')
      id=t[:request_id]
      if phase=='waiting'
        row=@store.send(:read, id)
        R.hset(A::ConversationState.redis_key(@id, "preview:#{row[:session_key]}"), 'reason', 'human_needed')
      else
        api(:patch, 'settings', { revision: @setting.revision, assistant_enabled: false })
      end
      R.rpush("release#{id}", 'go')
      waitkey("done#{id}")
      show(id, phase)
      if phase!='waiting'
        api(:patch, 'settings', { revision: @setting.revision+1, assistant_enabled: true })
        turn('material', 'ওটার কাপড় কী?')
      end
    }
  end

  %w[quote both].each do |mode|
    attempt("prior L #{mode}") {
      seed
      turn('old', 'Nila black L price?')
      turn(mode, 'na XL Sylhet e kal pabo?')
      turn('material', 'ওটার কাপড় কী?')
    }
  end
  attempt('fresh clarify') {
    seed
    turn('material', 'ওটার কাপড় কী?')
  }
  attempt('admission') {
    seed
    a=turn('old', 'Nila black L price?', hold: 'commit')
    id=a[:request_id]
    path='test_chat/turns'
    begin
      raise unless api(:post, path, a, 202)['turn_id']==id

      api(:post, path, a.merge(text: 'changed'), 409)
      fresh={ request_id: SecureRandom.uuid, text: 'XL price?', preview_session_id: @session }
      api(:post, path, fresh, 409)
      api(:post, path, fresh.merge(replacement: { turn_id: id, previous_text: 'wrong' }), 409)
      api(:post, path, fresh.merge(replacement: { turn_id: id }), 422)
      api(:delete, "#{path}/#{id}", {}, 204)
      api(:get, "#{path}/#{id}", {}, 404)
      api(:post, path, a, 404)
      puts 'PASS same-ID 202 conflicting 409 busy 409 stale 409 malformed 422 cancel 204 then GET and POST 404'
    ensure
      R.rpush("release#{id}", 'go')
    end
    waitkey("done#{id}")
    sid = Rails.application.message_verifier('plugent_test_chat').verify(@session).last
    history_key = A::ConversationMemory.new.history_key(@id, "preview:#{sid}")
    raise 'Late history after cancellation' if R.exists?(history_key)
  }
  attempt('quantity-location') {
    seed
    turn('both', 'na XL Sylhet e kal pabo?')
    turn('detail', '2 ta')
    turn('detail', 'deliver to Sylhet')
    turn('detail', 'English please')
    turn('material', 'ওটার কাপড় কী?')
  }
  attempt('changed stock') {
    seed
    t=turn('both', 'Nila black XL Sylhet e kal pabo?')
    api(:patch, "catalogue/#{@item.id}/variants/#{@xl.id}", { stock: 0, revision: @xl.revision })
    show(t[:request_id], 'stock zero')
    turn('two', '2 Nila black XL Sylhet?')
  }
  attempt('memory expires') {
    seed
    t=turn('both', 'Nila black XL Sylhet e kal pabo?')
    row=@store.send(:read, t[:request_id])
    m=A::ConversationMemory.new
    %i[context_key history_key].each { |k| R.expire(m.send(k, @id, "preview:#{row[:session_key]}"), 0) }
    turn('material', 'ওটার কাপড় কী?')
  }
  attempt('foreign') {
    seed
    api(:post, 'knowledge',
        { kind: 'delivery', title: 'Delivery condition', body: 'Sylhet delivery fee depends on parcel weight.', review_decision: 'publish' })
    turn('two', '2 Nila XL to Sylhet?')
    other=@session
    seed
    api(:post, 'test_chat/turns', { request_id: SecureRandom.uuid, text: 'XL?', preview_session_id: other }, 404)
    puts 'PASS foreign 404'
    turn('two', '2 Nila XL to Sylhet?')
    Plugent::ShopContext.with(account_id: @id, actor: @own, write: true) do
      @item.update!(name: 'Headset', price_bdt: 2400, revision: 2)
      @xl.update!(price_bdt: 2400, revision: 2)
    end
    @session=nil
    turn('detail', 'NILA-01 XL price?')
  }
end
require_relative 'additional'
puts({ groups: @groups, failures: @failures }.to_json)
exit 1 if @failures.any?
