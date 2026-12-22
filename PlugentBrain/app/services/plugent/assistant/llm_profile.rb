# frozen_string_literal: true

class Plugent::Assistant::LlmProfile
  class EligibilityError < StandardError; end

  ALLOWED_PROVIDERS = %w[groq gemini openai_compatible].freeze
  ALLOWED_DATA_SCOPES = %w[fictional_only approved_live].freeze
  DEFAULT_APPROVED_HOSTS = %w[api.groq.com generativelanguage.googleapis.com].freeze

  attr_reader :key, :provider, :model, :base_url, :credential_alias, :data_scope,
              :supports_tools, :input_rate_usd_per_m, :output_rate_usd_per_m, :cached_input_rate_usd_per_m,
              :max_output_tokens, :timeout_seconds, :revision, :free_tier, :fingerprint

  def initialize(attrs)
    data = attrs.transform_keys(&:to_sym)
    assign_identity(data)
    assign_limits(data)
    @fingerprint = compute_fingerprint
    freeze
  end

  def validate_eligibility!(require_tools: true, data_class: 'fictional_only', approved_hosts: self.class.approved_hosts)
    raise EligibilityError, 'invalid_profile_provider' unless ALLOWED_PROVIDERS.include?(provider)
    raise EligibilityError, 'invalid_profile_model' if model.blank?
    raise EligibilityError, 'provider_capability_unsupported' if require_tools && !supports_tools
    raise EligibilityError, 'data_scope_denied' unless data_scope_permitted?(data_class)

    validate_destination!(approved_hosts)
    validate_pricing!
    validate_credential!
    true
  end

  def resolve_credential
    return if credential_alias.blank?

    ENV[credential_alias].presence
  end

  def rates
    return unless input_rate_usd_per_m && output_rate_usd_per_m

    [input_rate_usd_per_m, output_rate_usd_per_m]
  end

  def to_public_h
    {
      key: key, provider: provider, model: model, data_scope: data_scope,
      supports_tools: supports_tools, revision: revision, fingerprint: fingerprint,
      max_output_tokens: max_output_tokens, timeout_seconds: timeout_seconds,
      input_rate_usd_per_m: input_rate_usd_per_m&.to_s('F'),
      output_rate_usd_per_m: output_rate_usd_per_m&.to_s('F'),
      cached_input_rate_usd_per_m: cached_input_rate_usd_per_m&.to_s('F'),
      free_tier: free_tier
    }
  end

  def self.approved_hosts
    extra = ENV.fetch('PLUGENT_APPROVED_LLM_HOSTS', '').split(',').map(&:strip).reject(&:blank?).map(&:downcase)
    (DEFAULT_APPROVED_HOSTS + extra).uniq
  end

  private

  def assign_identity(data)
    @key = data.fetch(:key).to_s.strip
    @provider = data.fetch(:provider).to_s.strip.downcase
    @model = data.fetch(:model).to_s.strip
    @base_url = data[:base_url].to_s.strip.presence
    @credential_alias = data[:credential_alias].to_s.strip.presence
    @data_scope = data.fetch(:data_scope, 'fictional_only').to_s.strip.downcase
    @supports_tools = data.fetch(:supports_tools, true) == true
  end

  def assign_limits(data)
    @input_rate_usd_per_m = parse_rate(data[:input_rate_usd_per_m])
    @output_rate_usd_per_m = parse_rate(data[:output_rate_usd_per_m])
    # Optional. Without it, cached input tokens settle at the full input rate.
    @cached_input_rate_usd_per_m = parse_rate(data[:cached_input_rate_usd_per_m])
    @max_output_tokens = (data[:max_output_tokens] || 512).to_i.clamp(64, 4096)
    @timeout_seconds = (data[:timeout_seconds] || 10.0).to_f.clamp(1.0, 60.0)
    @revision = (data[:revision] || 1).to_i
    @free_tier = data.fetch(:free_tier, false) == true
  end

  def validate_destination!(approved_hosts)
    uri = URI.parse(base_url.to_s)
    host = uri.host.to_s.downcase
    raise EligibilityError, 'unapproved_destination' unless permitted_uri?(uri) && host.present? && approved_hosts.include?(host)
  rescue URI::InvalidURIError
    raise EligibilityError, 'unapproved_destination'
  end

  def permitted_uri?(uri)
    return false if uri.userinfo || uri.query || uri.fragment

    uri.scheme == 'https' || (uri.scheme == 'http' && %w[localhost 127.0.0.1].include?(uri.host))
  end

  def validate_pricing!
    cached = cached_input_rate_usd_per_m
    return if rates.present? && (cached.nil? || cached <= input_rate_usd_per_m)

    raise EligibilityError, 'provider_pricing_unconfigured'
  end

  def validate_credential!
    return if provider == 'openai_compatible' && credential_alias.blank?
    raise EligibilityError, 'provider_unconfigured' if resolve_credential.blank?
  end

  def data_scope_permitted?(data_class)
    return false unless ALLOWED_DATA_SCOPES.include?(data_scope)
    return true if data_class.to_s == 'fictional_only'

    data_scope == 'approved_live'
  end

  def parse_rate(raw)
    return if raw.nil? || raw.to_s.strip.empty?

    value = BigDecimal(raw.to_s, exception: false)
    value if value&.finite? && value >= 0
  end

  def compute_fingerprint
    canonical = {
      key: key, provider: provider, model: model, base_url: base_url,
      credential_alias: credential_alias, data_scope: data_scope,
      supports_tools: supports_tools, revision: revision, free_tier: free_tier,
      input_rate_usd_per_m: input_rate_usd_per_m&.to_s('F'),
      output_rate_usd_per_m: output_rate_usd_per_m&.to_s('F'),
      max_output_tokens: max_output_tokens, timeout_seconds: timeout_seconds
    }
    # Added only when set, so fingerprints of profiles without a cached rate stay the same.
    canonical[:cached_input_rate_usd_per_m] = cached_input_rate_usd_per_m.to_s('F') if cached_input_rate_usd_per_m
    Digest::SHA256.hexdigest(JSON.generate(canonical))
  end
end
