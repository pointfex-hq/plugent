# frozen_string_literal: true

# Disposable local integration check. This uses Rails integration sessions, not the target-host HTTP benchmark.
abort 'Disposable test stack required' unless ENV['RAILS_ENV'] == 'test' && ENV['PLUGENT_DISPOSABLE_STACK'] == '1'

ENV['PLUGENT_PREVIEW_BENCHMARK'] = '1'
require_relative '../config/environment'
require 'sidekiq/rails'
require 'timeout'

module PreviewCandidateProvider
  Contract = Plugent::Assistant::ProviderContract

  module_function

  def configured? = true
  def supports_tools? = true
  def model = 'scripted'

  def complete(request)
    yield 100
    message = request.messages.last
    failure = message.content[/provider_timeout|provider_quota/]
    raise Plugent::Assistant::ProviderAdapter::Error, failure if failure
    return response('{broken', []) if message.content.include?('invalid_output')

    if message.role == 'tool'
      price = JSON.parse(message.content).fetch('claims').find { |claim| claim['kind'] == 'price' }
      return response("GROUNDED: #{price.fetch('ref')}", [])
    end

    args = { 'sku' => 'CHECK-01' }
    call = Contract::ToolCall.new(id: 'lookup', name: 'get_product_details', arguments: args, raw_arguments: args.to_json, malformed: false)
    response(nil, [call])
  end

  def response(content, calls)
    Contract::Response.new(content: content, tool_calls: calls, finish_reason: calls.empty? ? 'stop' : 'tool_calls',
                           usage: {}, provider: 'scripted', model: model, model_version: model, telemetry: {})
  end
end

class PreviewCandidate
  def initialize(shop, price)
    @shop = shop
    @price = price
    @owner = FactoryBot.create(:user, account: shop, role: :administrator)
    @headers = @owner.create_new_auth_token
    @path = "/api/v1/accounts/#{shop.id}/plugent/test_chat/turns"
    @client = ActionDispatch::Integration::Session.new(Rails.application)
  end

  def seed
    Plugent::ShopContext.with(account_id: @shop.id, actor: @owner, write: true) do
      Plugent::CatalogueItem.create!(account_id: @shop.id, kind: 'product', name: 'Test shirt', sku: 'CHECK-01',
                                     price_mode: 'fixed', price_bdt: @price, stock: 2, status: 'visible')
    end
  end

  def submit(failure = nil)
    @failure = failure
    @start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    @id = SecureRandom.uuid
    params = { request_id: @id, text: "Price of CHECK-01? #{@failure}".strip, preview_session_id: @session }
    @client.post(@path, params: params, headers: @headers, as: :json)
    raise "POST #{@client.response.status}" unless @client.response.status == 202
  end

  def check
    @client.get("#{@path}/#{@id}", headers: @headers, as: :json)
    raise "GET #{@client.response.status}" unless @client.response.status == 200

    data = @client.response.parsed_body.fetch('data')
    return if %w[queued running].include?(data['status'])

    @failure ? verify_failure(data) : verify(data)
    @session = data.fetch('preview_session_id')
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - @start
  end

  def verify_failure(data)
    raise "Unsafe fallback #{data['reason_code']}" unless data['outcome'] == 'safe_fallback' && data['sources'].blank?

    raise 'Incorrect fallback reason' unless data['reason_code'] == @failure

    puts JSON.generate(scenario: @failure, reason: data['reason_code'])
  end

  def verify(data)
    raise "Unexpected outcome #{data['reason_code']}" unless data['outcome'] == 'answer' && data['reply_text'].delete(',').include?(@price.to_s)
    raise 'Unexpected tool or spend' unless data.dig('trace', 'tool_calls') == 1 && data.dig('trace', 'reserved_micro_bdt') == 25_000
  end

  def self.batch(clients)
    pool = Concurrent::FixedThreadPool.new(5)
    futures = clients.map do |client|
      Concurrent::Promises.future_on(pool) { Rails.application.executor.wrap { client.submit } }
    end
    futures.each(&:value!)
    clients.map do |client|
      Concurrent::Promises.future_on(pool) { Rails.application.executor.wrap { client.await_reply } }
    end.map(&:value!)
  ensure
    pool&.shutdown
  end

  def await_reply
    Timeout.timeout(90) do
      loop do
        duration = check
        return duration if duration

        sleep 0.2
      end
    end
  end

  def self.use_runtime
    role = ENV.fetch('PLUGENT_TEST_RUNTIME_ROLE')
    ENV['POSTGRES_USERNAME'] = role
    ActiveRecord::Base.establish_connection(ActiveRecord::Base.connection_db_config.configuration_hash.merge(username: role))
    restricted = ActiveRecord::Base.connection.select_value('SELECT NOT (rolsuper OR rolbypassrls) FROM pg_roles WHERE rolname = current_user')
    raise 'Restricted runtime required' unless restricted
  end

  def self.run
    queue = "candidate_#{SecureRandom.hex(6)}"
    Plugent::PreviewTurnJob.queue_adapter = :sidekiq
    Plugent::PreviewTurnJob.queue_as queue.to_sym
    clients = [1347, 2896].flat_map { |price| shop_clients(price) }
    use_runtime
    pid = Process.spawn({ 'CANDIDATE_WORKER' => '1' }, 'bundle', 'exec', 'sidekiq', '-r', File.expand_path(__FILE__),
                        '-q', queue, '-c', '5', out: 'log/candidate_worker.log', err: [:child, :out])
    durations = (batch(clients) + batch(clients)).sort
    verify_failures(clients)
    report(durations)
  ensure
    if pid
      Process.kill('TERM', pid)
      Process.wait(pid)
    end
  end

  def self.report(durations)
    puts JSON.generate(turns: durations.size, mean: durations.sum / durations.size, p50: durations[49],
                       p95: durations[94], within_30: durations.count { |seconds| seconds <= 30 })
  end

  def self.verify_failures(clients)
    %w[provider_timeout provider_quota invalid_output].each_with_index do |failure, index|
      clients[index].submit(failure)
      clients[index].await_reply
    end
  end

  def self.shop_clients(price)
    shop = FactoryBot.create(:account)
    clients = Array.new(25) { new(shop, price) }
    clients.first.seed
    clients
  end
end

if ENV['CANDIDATE_WORKER']
  PreviewCandidate.use_runtime
  Plugent::Assistant::ProviderRouter.define_singleton_method(:for_agent) { PreviewCandidateProvider }
else
  PreviewCandidate.run
end
