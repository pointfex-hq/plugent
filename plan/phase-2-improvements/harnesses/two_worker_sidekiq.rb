# frozen_string_literal: true

require_relative 'stack'
C = A::ProviderContract

def event(x)
  id=Thread.current[:tid]
  R.rpush("ev#{id}", [ENV.fetch('HOSTNAME'), Process.pid, Process.clock_gettime(Process::CLOCK_MONOTONIC).round(4), x].to_json)
end

def barrier(label)
  t=Thread.current[:tid]
  return unless Thread.current[:cfg]['hold']==label && !Thread.current[:held]

  Thread.current[:held]=true
  event(label)
  if Thread.current[:cfg]['mode']=='crash'
    R.set("ready#{t}", Process.pid)
    Process.exit!(87)
  end
  R.set("ready#{t}", Process.pid)
  raise 'barrier timeout' unless R.blpop("release#{t}", timeout: 8)
end

module TrackJob
  def perform(account_id, actor_id, id, server_id)
    Thread.current[:tid]=id
    Thread.current[:cfg]=JSON.parse(R.get("cfg#{id}"))
    Thread.current[:held]=false
    event('start')
    tracer=TracePoint.new(:raise) do |tp|
      if tp.raised_exception.is_a?(NoMethodError) && tp.path.include?('/plugent/')
        event([tp.path, tp.lineno, tp.raised_exception.name])
      end
    end
    tracer.enable { super }
  ensure
    event('done')
    R.set("done#{id}", 1)
  end

  def complete_turn(*args)
    barrier('commit')
    super
  end
end
Plugent::PreviewTurnJob.prepend(TrackJob)
A::Agent::BudgetGuard.prepend(Module.new do
  def authorize_dispatch!(...)
    barrier('reserved')
    super
  end
end)
A::SpendLedger.prepend(Module.new do
  def mark_dispatching!(**args)
    raise 'prior validation failed' if Thread.current[:cfg]['hold']=='validated' && !yield

    barrier('validated')
    raise ActiveRecord::ConnectionNotEstablished if Thread.current[:cfg]['mode']=='pg_fault'

    super
  end
end)
A::Agent::TurnTrace.prepend(Module.new do
  def current_claim?
    raise Redis::CannotConnectError if Thread.current[:cfg]['mode']=='redis_fault' && Thread.current[:held]

    super
  end
end)
module Fake
  extend self
  def configured? = Thread.current[:cfg]['mode']!='offline'
  def supports_tools? = true
  def model = 'scripted'

  def complete(req)
    cfg=Thread.current[:cfg]
    mode=cfg['mode']
    barrier('before')
    guard = yield 100, { provider: 'groq', model: model, credential_alias: "fictional#{cfg['item']}", wire_bytes: 400,
                         rates: [BigDecimal('0.1'), BigDecimal('0.4')] }
    barrier('authorized')
    if guard.respond_to?(:call) && !guard.call
      event('fenced')
      raise A::ProviderAdapter::Error.new('attempt_fenced', { stage: 'budget_reserve', failure_class: 'unknown' })
    end
    event('dispatch')
    barrier('http')
    raise A::ProviderAdapter::Error.new('provider_timeout', { stage: 'http_exchange', failure_class: 'timeout' }) if mode == 'timeout'

    last=req.messages.last
    calls=[]
    text=nil
    tool=last.role=='tool'
    if tool && !(mode=='both' && last.name=='get_product_details')
      payload=JSON.parse(last.content)
      cs=payload['claims']||[]
      event(cs.map { |x| x['kind'] }.join(','))
      kind={ 'old'=>'price', 'material'=>'material', 'fee'=>'fee', 'detail'=>'price', 'simple'=>'price' }.fetch(mode, 'order_quote')
      event('private_marker') if last.content.include?('NEVER_PUBLIC_49')
      ref=cs.find { |x| x['kind']==kind }&.fetch('ref')
      text=ref ? (mode=='both'||mode=='quote' ? "SUMMARY: #{ref} | delivery_eta" : "GROUNDED: #{ref}") : 'UNAVAILABLE'
    else
      name='get_product_details'
      args={ 'item_id'=>cfg['item'], 'variant_query'=>'XL' }
      case mode
      when 'budget', 'preference', 'variant'
        text = "CLARIFY: #{mode}"
      when 'forged'
        text = 'GROUNDED: NEVER_PUBLIC_49'
      when 'split', 'excess'
        name = 'calculate_quote'
        line = { 'item_id' => cfg['item'], 'variant_id' => cfg['xl'], 'quantity' => mode == 'split' ? 1 : 2 }
        args = { 'lines' => [line, line.dup], 'location' => 'Sylhet' }
      when 'food'
        name='calculate_quote'
        args = { 'lines' => [{ 'item_id' => cfg['food'], 'quantity' => 2 }] }
      when 'fee'
        name='get_delivery_fee'
        args={ 'location'=>'Sylhet' }
      when 'simple'
        args={ 'sku'=>'SMK-1750' }
      when 'material'
        sel=req.messages.select { |m| m.role=='system' }.map(&:content).join[/Selected product: item_id=(\d+)/, 1]
        event("saved=#{sel}")
        text='CLARIFY: item' unless sel
        args={ 'item_id'=>sel.to_i }
      when 'both', 'quote', 'two'
        if mode!='both'||tool
          name='calculate_quote'
          args={ 'lines'=>[{ 'item_id'=>cfg['item'], 'variant_id'=>cfg['xl'], 'quantity'=>mode=='two' ? 2 : 1 }], 'location'=>'Sylhet' }
        end
      when 'old'
        args={ 'item_id'=>cfg['item'], 'variant_query'=>'L' }
      end
      unless text
        event(name)
        calls=[C::ToolCall.new("t#{req.messages.size}", name, args, args.to_json, false)]
      end
    end
    C::Response.new(text, calls, text ? 'stop' : 'tool_calls', cfg['missing'] ? nil : { input_tokens: 40, output_tokens: 15 }, 'groq', model, nil, {})
  rescue => e
    event([e.class.name, e.backtrace.first])
    raise
  end
end
A::ProviderRouter.define_singleton_method(:for_agent) { Fake }
