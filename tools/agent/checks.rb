# frozen_string_literal: true

def ledger(id)
  server_id = @server_ids.fetch(id)
  A::SpendLedger.new.send(:with_assistant_ledger_tx, @id) do
    Plugent::LlmAttemptLedger.where(account_id: @id, turn_id: server_id).order(:attempt_no).pluck(:attempt_no, :state)
  end
end

def verify_group(label)
  first, second, third, fourth = @results
  last = @results.last
  case label
  when /^F3 /
    raise unless first[:reply].include?('1670') && first[:history] == 2 && first[:variant]['size']=='XL'
    raise unless second[:reason]=='superseded' && second[:reply].nil? && last[:reply].include?('Cotton')
    raise unless first[:events].first.first != second[:events].first.first

    marker = second[:case]
    events = second[:events].map(&:last)
    raise unless events.include?(marker)
    raise if events.drop(events.index(marker)).include?('dispatch')

    expected = { 'before' => ['cancelled_before_dispatch'], 'reserved'=>['cancelled_before_dispatch'], 'validated'=>['cancelled_before_dispatch'],
                 'http' => [label.end_with?('unknown') ? 'unknown' : 'settled'], 'commit'=>%w[settled settled],
                 'authorized' => ['unknown'] }
    raise unless second[:ledger].map(&:last) == expected.fetch(marker)
    raise unless last[:history] == 4 && last[:item]=='NILA-01'
  when 'F2 global', 'F2 linked'
    raise unless first[:reply].include?('3220') && [second, third].all? { |r| r[:reason]=='stale_evidence' && !r[:reply] }
    raise if [fourth, last].any? { |r| r[:reply].to_s.match?(/120|3220/) }
  when 'F2 unrelated'
    raise unless @results.take(4).all? { |r| r[:reply].include?('3220') }
  when 'F2 settings'
    raise unless second[:reason]=='assistant_disabled' && last[:reply].include?('3250')
  when /^F4 /
    raise unless last[:history]==6 && last[:reply].include?('Cotton')
    raise unless label.end_with?('control') || (third[:reason]=='stale_evidence' && third[:history]==4)
  when /^prior L/
    raise unless first[:variant]['size']=='L' && second[:variant]['size']=='XL' && last[:reply].include?('Cotton')
  when 'fresh clarify', 'memory expires'
    raise unless last[:reason]=='clarify_item' && last[:history].zero? && !last[:item]
  when /^disable/
    raise unless @results[-2][:reason]=='assistant_disabled' && last[:reason]=='clarify_item'
  when 'waiting'
    raise unless last[:history].zero? && last[:reason]=='stale_context'
  when 'simple'
    raise unless last[:reason]=='offline_verified_answer' && second[:reply].include?('Cotton')
  when 'foreign'
    raise unless second[:reply].include?('3220') && last[:reply].include?('2400')
  when 'changed stock'
    raise unless second[:reason]=='stale_evidence' && !last[:reply].to_s.include?('3220')
  when 'quantity-location'
    raise unless second[:quantity] == 2 && third[:location] == 'sylhet'
    raise unless last[:reply].include?('Cotton') && last[:history] == 10
  end
end
