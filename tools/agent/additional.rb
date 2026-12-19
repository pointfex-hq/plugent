# frozen_string_literal: true

%w[quote both].each { |mode| attempt("F3 #{mode} authorized") { race(mode, 'authorized') } }

def change_control(pause)
  store = A::LlmControlStore.new
  store.with_control_tx do
    row = store.locked_current
    row.update!(paused: pause, generation: row.generation + 1)
  end
end

%w[pg_fault redis_fault pause generation cancel duplicate].each do |mode|
  attempt(mode) do
    seed
    id = turn(mode, 'Nila XL price?', hold: 'reserved')[:request_id]
    begin
      case mode
      when 'pause', 'generation'
        change_control(mode=='pause')
      when 'cancel'
        api(:delete, "test_chat/turns/#{id}", {}, 204)
      when 'duplicate'
        Plugent::PreviewTurnJob.set(queue: :diag2).perform_later(@id, @own.id, id, @server_ids.fetch(id))
        waitkey("done#{id}")
        R.del("done#{id}")
      end
      R.rpush("release#{id}", 'go')
      waitkey("done#{id}")
      events = R.lrange("ev#{id}", 0, -1).map { |v| JSON.parse(v) }
      attempts = ledger(id)
      puts({ control: mode, events: events, ledger: attempts }.to_json)
      if mode=='duplicate'
        raise unless events.map(&:first).uniq.size==2 && attempts==[[1, 'settled'], [2, 'settled']]
      else
        raise unless events.none? { |v| v.last=='dispatch' } && attempts==[[1, 'cancelled_before_dispatch']]
      end
    ensure
      change_control(false) if mode=='pause'
    end
  end
end

attempt('resume') do
  seed
  complaint = turn('detail', 'Price? Ager order ta chera ashche.')
  raise unless @results.last[:reason]=='human_needed'

  turn('detail', 'Hello')
  raise unless @results.last[:reason]=='waiting_for_human'

  payload = { preview_session_id: @session, handoff_turn_id: complaint[:request_id] }
  pending = SecureRandom.uuid
  Plugent::PreviewTurnJob.queue_as(:parked)
  api(:post, 'test_chat/turns', { request_id: pending, preview_session_id: @session, text: 'Hello' }, 202)
  api(:post, 'test_chat/resume', payload, 204)
  api(:post, 'test_chat/resume', payload, 409)
  raise if @store.claim(pending)
  raise unless @store.show(pending)[:status]=='superseded'

  turn('simple', 'What is the price of SMK-1750?')
  raise unless @results.last[:reply].include?('1750')
end

attempt('Q3') do
  seed
  api(:post, 'test_chat/turns', { request_id: SecureRandom.uuid, photo: 'disabled' }, 503)
  turn('simple', 'What is the price of SMK-1750?')
  raise unless @results.last[:reply].include?('1750')
end

attempt('F1') do
  seed
  2.times {
    Plugent::KnowledgeGapCapture.record(account_id: @id, actor: @own, message: 'বাদাম আছে?', reason: 'agent_answer', missing_topics: ['allergens'])
  }
  gap = api(:get, 'knowledge/gaps').sole
  raise unless gap['topic']=='allergens'

  api(:delete, "knowledge/gaps/#{gap.fetch('id')}")
  Plugent::KnowledgeGapCapture.record(account_id: @id, actor: @own, message: 'badam ache?', reason: 'agent_answer', missing_topics: ['allergens'])
  raise unless api(:get, 'knowledge/gaps').empty?
end

attempt('Food C') do
  seed
  Plugent::ShopContext.with(account_id: @id, actor: @own, write: true) do
    @simple.update!(name: 'Rice Box', price_bdt: 350)
  end
  turn('food', '২টা রাইস বক্স ডেলিভারিসহ কত? বাদাম আছে?')
  raise unless @results.last[:reply].include?('700') && @results.last[:reply].include?('নিশ্চিত করতে পারছি না') && api(:get, 'knowledge/gaps').any? { |gap| gap['topic']=='allergens' }
end
