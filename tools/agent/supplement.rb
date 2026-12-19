# frozen_string_literal: true

%w[before reserved validated http].each_with_index do |phase, index|
  scenario("S0#{index + 1}") do
    race('both', phase)
    verify_group("F3 both #{phase}")
  end
end
%w[global linked unrelated].each_with_index do |kind, index|
  scenario("S0#{index + 5}") do
    faq(kind)
    verify_group("F2 #{kind}")
  end
end
%w[poll replay].each_with_index do |kind, index|
  scenario("S0#{index + 8}") do
    stale(kind)
    verify_group("F4 #{kind}")
  end
end
[
  ['SMK-1750 er dam koto? ager order ta chera ashche!', 'human_needed'],
  ['I want to talk to a human', 'human_requested'],
  ['Price of SMK-1750?', 'customer_rate_limited'],
  ['Can I pay by card?', 'customer_rate_limited'],
  ['Gas leak', 'safety_emergency']
].each_with_index do |(text, reason), index|
  scenario("S#{index + 10}") do
    budget = A::ReplyBudget.new
    A::ReplyBudget::PREVIEW_TURNS_PER_MINUTE.times { raise if budget.rate(@id, "preview-owner:#{@own.id}") }
    row = defer('detail', text)
    raise unless row[:reason] == reason
    if reason != 'customer_rate_limited'
      raise unless defer('detail', 'Price?')[:reason] == 'waiting_for_human'
    end
    no_calls!
  end
end
scenario('S15') do
  answer('old', 'Nila black L price?', /1450/)
  answer('quote', 'na XL Sylhet e kal pabo?', /1670/)
  answer('material', 'ওটার কাপড় কী?', /Cotton/)
  verify_group('prior L quote')
end
scenario('S16') do
  first = turn('detail', 'Nila XL price?')
  row = @store.send(:read, first[:request_id])
  memory = A::ConversationMemory.new
  memory.clear(account_id: @id, session_key: "preview:#{row[:session_key]}")
  raise unless defer('material', 'ওটার কাপড় কী?')[:reason] == 'clarify_item'
end
