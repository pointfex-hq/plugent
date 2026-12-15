# frozen_string_literal: true

abort 'Disposable diagnostics only' unless ENV['RAILS_ENV'] == 'test' &&
                                           ENV['PLUGENT_DISPOSABLE_STACK'] == '1' && ENV['POSTGRES_DATABASE'] == 'plugent_diag' &&
                                           ENV['POSTGRES_USERNAME'] == 'plugent_diag_runtime' && ENV['REDIS_URL'].end_with?('/1') &&
                                           ENV['PLUGENT_PHOTO_MATCHING_DISABLED'] == 'true' &&
                                           %w[GROQ_API_KEY GEMINI_API_KEY PLUGENT_OPENAI_COMPATIBLE_API_KEY PLUGENT_LLM_PROFILES_JSON].all? { |key|
                                             ENV[key].to_s.empty?
                                           }

require File.expand_path('config/environment', Dir.pwd)
require 'sidekiq/rails'
require 'timeout'
abort unless Account.connection.current_database == 'plugent_diag' &&
             Account.connection.select_value("SELECT current_user='plugent_diag_runtime' AND NOT (rolsuper OR rolbypassrls) FROM pg_roles WHERE rolname=current_user")
$stdout.sync = true
R = Redis.new(url: ENV.fetch('REDIS_URL'))
A = Plugent::Assistant
Plugent::PreviewTurnJob.queue_adapter = :sidekiq
