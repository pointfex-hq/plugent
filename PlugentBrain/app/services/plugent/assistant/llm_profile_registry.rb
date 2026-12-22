# frozen_string_literal: true

class Plugent::Assistant::LlmProfileRegistry
  Profile = Plugent::Assistant::LlmProfile

  def initialize(profiles: nil)
    @profiles = (profiles || load_from_env).index_by(&:key)
  end

  def all
    @profiles.values
  end

  def fetch(key)
    @profiles[key.to_s]
  end

  def default_profile
    @profiles['default'] || @profiles.values.first
  end

  def build_router(profile, require_tools: true, data_class: 'fictional_only', circuit: Plugent::Assistant::ProviderRouter::CIRCUIT)
    raise Profile::EligibilityError, 'profile_not_found' unless profile.is_a?(Profile)

    profile.validate_eligibility!(require_tools: require_tools, data_class: data_class)
    adapter = build_adapter(profile)
    Plugent::Assistant::ProviderRouter.new(providers: [adapter], circuit: circuit, allow_fallback: false)
  end

  private

  def load_from_env
    raw = ENV['PLUGENT_LLM_PROFILES_JSON'].presence
    return parse_json_profiles(raw) if raw

    Array(default_env_profile)
  end

  def parse_json_profiles(raw)
    parsed = JSON.parse(raw)
    return [] unless parsed.is_a?(Array)

    parsed.filter_map { |entry| Profile.new(entry) if entry.is_a?(Hash) && entry['key'].present? }
  rescue JSON::ParserError
    []
  end

  def default_env_profile
    provider_name = configured_provider_name
    spec = Plugent::Assistant::ProviderConfig::ADAPTERS[provider_name]
    model = spec && (ENV[spec[:model_env]].presence || ENV['PLUGENT_LLM_MODEL'].presence)
    return if model.blank?

    build_default_profile(provider_name, spec, model)
  end

  def configured_provider_name
    (ENV['PLUGENT_LLM_PROVIDER'].presence || ENV['PLUGENT_PRIMARY_PROVIDER'].presence || 'groq').downcase
  end

  def build_default_profile(provider_name, spec, model)
    rates = resolve_default_rates(spec[:klass].call, provider_name, model)
    Profile.new(
      **Plugent::Assistant::ProviderConfig.generation_limits,
      key: 'default', provider: provider_name, model: model,
      base_url: ENV[spec[:base_url_env]].presence || ENV['PLUGENT_LLM_BASE_URL'].presence || spec[:default_base_url],
      credential_alias: ENV[spec[:key_env]].present? ? spec[:key_env] : 'PLUGENT_LLM_API_KEY',
      data_scope: 'fictional_only',
      supports_tools: ENV[spec[:supports_tools_env]].to_s.downcase != 'false',
      input_rate_usd_per_m: rates&.first, output_rate_usd_per_m: rates&.last,
      cached_input_rate_usd_per_m: default_cached_rate(provider_name, model)
    )
  end

  # Read only with the matching rates model, like the input and output rates.
  def default_cached_rate(provider_name, model)
    prefix = "PLUGENT_#{provider_name.upcase}"
    ENV["#{prefix}_CACHED_INPUT_RATE_USD_PER_M"].presence if ENV["#{prefix}_RATES_MODEL"] == model
  end

  def resolve_default_rates(adapter_klass, provider_name, model)
    prefix = "PLUGENT_#{provider_name.upcase}"
    if ENV["#{prefix}_RATES_MODEL"] == model && ENV["#{prefix}_INPUT_RATE_USD_PER_M"].present?
      return [ENV.fetch("#{prefix}_INPUT_RATE_USD_PER_M", nil), ENV.fetch("#{prefix}_OUTPUT_RATE_USD_PER_M", nil)]
    end

    adapter_klass::RATES[model]
  end

  def build_adapter(profile)
    spec = Plugent::Assistant::ProviderConfig::ADAPTERS.fetch(profile.provider)
    spec[:klass].call.new(
      key: profile.resolve_credential, model: profile.model, base_url: profile.base_url,
      timeout_seconds: profile.timeout_seconds, max_output_tokens: profile.max_output_tokens,
      supports_tools: profile.supports_tools, require_key: spec[:require_key],
      profile_rates: profile.rates, profile_cached_input_rate: profile.cached_input_rate_usd_per_m, profile_key: profile.key,
      profile_fingerprint: profile.fingerprint, credential_alias: profile.credential_alias
    )
  end
end
