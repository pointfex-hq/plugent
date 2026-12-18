# frozen_string_literal: true

# Run only in a disposable test stack. Sidekiq loads this same file in the child.
abort 'Requires an isolated test stack' unless ENV['RAILS_ENV'] == 'test' && ENV['PLUGENT_DISPOSABLE_STACK'] == '1'

require_relative '../config/environment'
require 'timeout'
require 'sidekiq/rails'

module InterruptedPreviewProvider
  module_function

  def configured?
    if ENV['PROBE_BEFORE_DISPATCH']
      Redis.new(**Redis::Config.app).incr("#{ENV.fetch('PROBE_KEY')}:ready")
      sleep 60
    end
    true
  end

  def supports_tools? = true
  def model = 'scripted-interruption'

  def complete(_request)
    yield 100
    Redis.new(**Redis::Config.app).incr(ENV.fetch('PROBE_KEY'))
    sleep 60
    raise 'Worker was not stopped'
  end
end

if ENV['PROBE_KEY']
  Plugent::Assistant::ProviderRouter.define_singleton_method(:for_agent) { InterruptedPreviewProvider }
  Plugent::PreviewTurnJob.after_perform do
    Redis.new(**Redis::Config.app).incr("#{ENV.fetch('PROBE_KEY')}:finished")
  end
else
  class PreviewInterruptionProbe
    def initialize
      @redis = Redis.new(**Redis::Config.app)
      @id = SecureRandom.uuid
      @queue = "preview_probe_#{@id}"
      @shop = FactoryBot.create(:account)
      @owner = FactoryBot.create(:user, account: @shop, role: :administrator)
      @store = Plugent::Assistant::PreviewTurns.new(account_id: @shop.id, actor_id: @owner.id)
      @key = Plugent::Assistant::PreviewKeys.new(account_id: @shop.id, actor_id: @owner.id).turn(@id)
      Plugent::PreviewTurnJob.queue_adapter = :sidekiq
    end

    def run
      create_turn
      before_dispatch = ENV.fetch('PROBE_BEFORE_DISPATCH', nil)
      marker = before_dispatch ? "#{@queue}:ready" : @queue
      with_worker do
        enqueue
        wait_until { @redis.get(marker) == '1' }
      end
      reserved = spend
      raise 'Unexpected reservation' unless before_dispatch ? reserved.zero? : reserved.positive?
      raise 'Missing claim' unless @store.show(@id)[:status] == 'running'

      with_worker do
        enqueue
        wait_until { @redis.get("#{@queue}:finished") == '1' }
        @redis.expire(@key, 1500) # Advance the isolated turn past its running deadline.
        enqueue
        wait_until { @redis.get("#{@queue}:finished") == '2' }
      end
      verify(reserved, before_dispatch ? 0 : 1)
    end

    private

    def create_turn
      @store.create(request_id: @id, text: 'What is the price of cotton shirts?', preview_session_id: nil) do |_, server_id|
        @server_id = server_id
      end
    end

    def verify(reserved, calls)
      turn = @store.show(@id)
      raise 'Missing terminal failure' unless turn[:reason_code] == 'preview_worker_timeout' && turn[:status] == 'failed'
      raise 'Duplicate spend' unless @redis.get(@queue).to_i == calls && spend == reserved

      session = JSON.parse(@redis.get(@key)).fetch('session_key')
      snapshot = Plugent::Assistant::ConversationMemory.new.read_snapshot(account_id: @shop.id, session_key: "preview:#{session}")
      raise 'Unexpected history' unless snapshot[:history].empty? && snapshot[:version].zero?

      puts "PASS queued -> running -> failed, calls=#{calls}, reserved_micro_bdt=#{reserved}, history=0"
    end

    def spend
      Plugent::Assistant::ReplyBudget.new.usage(@shop.id).fetch(:model_reserved_micro_bdt)
    end

    def enqueue
      Plugent::PreviewTurnJob.set(queue: @queue).perform_later(@shop.id, @owner.id, @id, @server_id)
    end

    def wait_until
      Timeout.timeout(30) { sleep 0.1 until yield }
    end

    def with_worker
      pid = Process.spawn({ 'PROBE_KEY' => @queue }, 'bundle', 'exec', 'sidekiq', '-r', File.expand_path(__FILE__),
                          '-q', @queue, '-c', '1', out: 'log/preview_probe.log', err: [:child, :out])
      yield
    ensure
      if pid
        Process.kill('KILL', pid)
        Process.wait(pid)
      end
    end
  end

  PreviewInterruptionProbe.new.run
end
