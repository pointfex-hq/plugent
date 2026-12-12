class FictionalOwnerWorkflow
  ACCOUNT = 1
  PREFIX = '/api/v1/accounts/1/plugent'
  MODELS = %w[model_written_replies assistant_channel_overrides].freeze

  def initialize(user)
    @headers = user.create_new_auth_token
    @session = ActionDispatch::Integration::Session.new(Rails.application)
  end

  def request(method, path, status, params = nil)
    @session.public_send(method, PREFIX + path, headers: @headers, params: params, as: :json)
    raise "#{method} #{path}: expected HTTP #{status}; got #{@session.response.status}" unless @session.response.status == status

    JSON.parse(@session.response.body)
  end

  def settings
    request(:get, '/settings', 200).fetch('data')
  end

  def configure(values)
    request(:patch, '/settings', 200, values.merge('revision' => settings.fetch('revision')))
  end

  def model_enabled(value)
    configure('model_written_replies' => value, 'assistant_channel_overrides' => {})
  end

  def turn(question, session_id: nil)
    Thread.current[:fictional_reply_metrics] = nil
    before = PROVIDER.requests.size
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    submitted = request(:post, '/test_chat/turns', 202,
                        { request_id: SecureRandom.uuid, preview_session_id: session_id, text: question }).fetch('data')
    reply = request(:get, "/test_chat/turns/#{submitted.fetch('turn_id')}", 200).fetch('data')
    metrics = Thread.current[:fictional_reply_metrics] || {}
    http_calls = PROVIDER.requests.drop(before)
    raise 'Reply exceeded the one-call budget' if http_calls.size > 1 || metrics.fetch(:call_count, 0) > 1

    reply.merge('metrics' => metrics, 'http' => http_calls, 'elapsed_ms' => ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round,
                'preview_session_id' => submitted.fetch('preview_session_id'))
  end
end

def check(label, passed)
  puts JSON.generate(check: label, pass: !!passed)
end

def log_reply(case_name, path, response)
  puts JSON.generate(test: case_name, path: path, outcome: response['outcome'], reason: response['reason_code'],
                     reply: response['reply_text'], sources: response.fetch('sources', []).map { |source| source.slice('kind', 'fields_used') },
                     elapsed_ms: response['elapsed_ms'], metrics: response['metrics'], http: response['http'])
end

owner = User.find(1)
workflow = FictionalOwnerWorkflow.new(owner)
original = workflow.settings.slice(*FictionalOwnerWorkflow::MODELS)
begin
  workflow.model_enabled(true)
  if ENV['PLUGENT_FICTIONAL_STAGE'] == 'smoke'
    response = workflow.turn('P2-DHK-TAN dam koto ar Banani DNCC delivery charge koto?')
    log_reply('smoke', 'groq', response)
    abort 'Groq did not pass Owner Test Chat validation' unless response['reason_code'] == 'model_tailored' &&
                                                               response['reply_text'].include?('৳635') && response['reply_text'].include?('৳60') &&
                                                               response.fetch('http').one?
  else
    load '/tmp/fallback-quality-cases.rb'
  end
ensure
  workflow.configure(original.merge('model_written_replies' => false, 'assistant_channel_overrides' => {}))
end
