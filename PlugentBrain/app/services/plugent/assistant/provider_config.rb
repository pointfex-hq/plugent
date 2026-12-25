# frozen_string_literal: true

class Plugent::Assistant::ProviderConfig
  DEFAULT_TIMEOUT_SECONDS = 20.0
  DEFAULT_MAX_OUTPUT_TOKENS = 512
  MIN_TIMEOUT_SECONDS = 1.0
  MAX_TIMEOUT_SECONDS = 60.0
  MIN_OUTPUT_TOKENS = 64
  MAX_OUTPUT_TOKENS = 4096

  ADAPTERS = {
    'groq' => {
      klass: -> { Plugent::Assistant::Groq },
      key_env: 'GROQ_API_KEY',
      model_env: 'PLUGENT_GROQ_MODEL',
      base_url_env: 'PLUGENT_GROQ_BASE_URL',
      supports_tools_env: 'PLUGENT_GROQ_SUPPORTS_TOOLS',
      default_base_url: 'https://api.groq.com/openai/v1',
      require_key: true
    },
    'gemini' => {
      klass: -> { Plugent::Assistant::Gemini },
      key_env: 'GEMINI_API_KEY',
      model_env: 'PLUGENT_GEMINI_MODEL',
      base_url_env: 'PLUGENT_GEMINI_BASE_URL',
      supports_tools_env: 'PLUGENT_GEMINI_SUPPORTS_TOOLS',
      default_base_url: 'https://generativelanguage.googleapis.com/v1beta',
      require_key: true
    },
    'openai_compatible' => {
      klass: -> { Plugent::Assistant::OpenaiCompatible },
      key_env: 'PLUGENT_OPENAI_COMPATIBLE_API_KEY',
      model_env: 'PLUGENT_OPENAI_COMPATIBLE_MODEL',
      base_url_env: 'PLUGENT_OPENAI_COMPATIBLE_BASE_URL',
      supports_tools_env: 'PLUGENT_OPENAI_COMPATIBLE_SUPPORTS_TOOLS',
      default_base_url: nil,
      require_key: false
    }
  }.freeze

  def self.providers_from_env(primary_default: 'groq', allow_generic_env: true, allow_fallback: true)
    names = selected_names(primary_default: primary_default, allow_generic_env: allow_generic_env)
    names = names.first(1) unless allow_fallback
    names.each_with_index.filter_map do |name, index|
      build_provider(name, primary: index.zero?, allow_generic_env: allow_generic_env)
    end
  end

  def self.selected_names(primary_default:, allow_generic_env:)
    primary = (allow_generic_env ? ENV['PLUGENT_LLM_PROVIDER'].presence : nil) ||
              ENV['PLUGENT_PRIMARY_PROVIDER'].presence || primary_default
    fallback = (allow_generic_env ? ENV['PLUGENT_LLM_FALLBACK_PROVIDER'].presence : nil) ||
               ENV['PLUGENT_FALLBACK_PROVIDER'].presence
    [primary, fallback].compact.map(&:downcase).uniq
  end

  def self.build_provider(name, primary:, allow_generic_env:)
    spec = ADAPTERS[name]
    return unless spec

    use_generic = primary && allow_generic_env
    key = env_value(spec[:key_env], use_generic ? 'PLUGENT_LLM_API_KEY' : nil)
    if name == 'openai_compatible' && ENV['PLUGENT_LIVE_PROFILE'].present?
      profile = JSON.parse(File.read(ENV.fetch('PLUGENT_LIVE_PROFILE'), encoding: 'bom|utf-8'))
      return unless profile['baseUrl'].to_s.sub(%r{/+\z}, '') == ENV[spec[:base_url_env]] && profile['model'] == ENV[spec[:model_env]]

      key = profile['apiKey'].presence
      return unless key
    end
    spec[:klass].call.new(
      key: key,
      model: env_value(spec[:model_env], use_generic ? 'PLUGENT_LLM_MODEL' : nil),
      base_url: env_value(spec[:base_url_env], use_generic ? 'PLUGENT_LLM_BASE_URL' : nil) || spec[:default_base_url],
      timeout_seconds: configured_timeout,
      max_output_tokens: configured_max_output_tokens,
      supports_tools: configured_supports_tools(spec[:supports_tools_env], use_generic),
      allow_generic_rates: use_generic,
      require_key: spec[:require_key]
    )
  rescue JSON::ParserError, SystemCallError
    nil
  end

  def self.env_value(specific_key, generic_key)
    ENV[specific_key].presence || (generic_key ? ENV[generic_key].presence : nil)
  end

  def self.generation_limits
    { timeout_seconds: configured_timeout, max_output_tokens: configured_max_output_tokens }
  end

  def self.configured_timeout
    raw = ENV['PLUGENT_LLM_TIMEOUT_SECONDS'].presence
    return DEFAULT_TIMEOUT_SECONDS unless raw

    Float(raw).clamp(MIN_TIMEOUT_SECONDS, MAX_TIMEOUT_SECONDS)
  rescue ArgumentError
    DEFAULT_TIMEOUT_SECONDS
  end

  def self.agentic_output_tokens
    ENV['PLUGENT_LLM_MAX_OUTPUT_TOKENS'].present? ? configured_max_output_tokens : 1024
  end

  def self.configured_max_output_tokens
    raw = ENV['PLUGENT_LLM_MAX_OUTPUT_TOKENS'].presence
    return DEFAULT_MAX_OUTPUT_TOKENS unless raw

    Integer(raw, 10).clamp(MIN_OUTPUT_TOKENS, MAX_OUTPUT_TOKENS)
  rescue ArgumentError
    DEFAULT_MAX_OUTPUT_TOKENS
  end

  def self.configured_supports_tools(specific_key, use_generic)
    raw = env_value(specific_key, use_generic ? 'PLUGENT_LLM_SUPPORTS_TOOLS' : nil)
    return true if raw.nil?

    raw.downcase != 'false'
  end

  private_class_method :selected_names, :build_provider, :env_value, :configured_timeout,
                       :configured_max_output_tokens, :configured_supports_tools
end
