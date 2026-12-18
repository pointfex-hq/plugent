# Sentry can capture an unfiltered request body independently of Rails parameter filtering.
module PlugentPreviewEventFilter
  def self.call(event, _hint)
    return if event.request&.url.to_s.match?(%r{/plugent/test_chat(?:[/?]|\z)})

    event
  end
end

if ENV['SENTRY_DSN'].present?
  Sentry.init do |config|
    config.before_send = PlugentPreviewEventFilter.method(:call)
    config.before_send_transaction = PlugentPreviewEventFilter.method(:call)
    config.dsn = ENV['SENTRY_DSN']
    config.enabled_environments = %w[staging production]

    # To activate performance monitoring, set one of these options.
    # We recommend adjusting the value in production:
    config.traces_sample_rate = 0.1 if ENV['ENABLE_SENTRY_TRANSACTIONS']

    config.excluded_exceptions += ['Rack::Timeout::RequestTimeoutException', 'MutexApplicationJob::LockAcquisitionError']

    # to track post data in sentry
    config.send_default_pii = true unless ENV['DISABLE_SENTRY_PII']
  end
end
