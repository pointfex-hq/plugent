# frozen_string_literal: true

class Plugent::Assistant::ProviderRateLimiter
  WINDOW_SECONDS = 60
  DEFAULT_COOLDOWN_SECONDS = 5
  MAX_COOLDOWN_SECONDS = 60
  DEFAULT_CREDENTIAL_RPM = 60
  DEFAULT_CREDENTIAL_TPM = 120_000
  DEFAULT_SHOP_RPM = 60
  DEFAULT_SHOP_TPM = 60_000

  ADMIT_SCRIPT = <<~LUA
    if redis.call('EXISTS', KEYS[1]) == 1 then return 'cooldown' end
    local est = tonumber(ARGV[1])
    local cred_rpm = tonumber(redis.call('GET', KEYS[2]) or '0')
    local cred_tpm = tonumber(redis.call('GET', KEYS[3]) or '0')
    local shop_rpm = tonumber(redis.call('GET', KEYS[4]) or '0')
    local shop_tpm = tonumber(redis.call('GET', KEYS[5]) or '0')
    if cred_rpm + 1 > tonumber(ARGV[2]) or cred_tpm + est > tonumber(ARGV[3]) then return 'provider_rate_limited' end
    if shop_rpm + 1 > tonumber(ARGV[4]) or shop_tpm + est > tonumber(ARGV[5]) then return 'customer_rate_limited' end
    local ttl = tonumber(ARGV[6])
    if redis.call('INCR', KEYS[2]) == 1 then redis.call('EXPIRE', KEYS[2], ttl) end
    if redis.call('INCRBY', KEYS[3], est) == est then redis.call('EXPIRE', KEYS[3], ttl) end
    if redis.call('INCR', KEYS[4]) == 1 then redis.call('EXPIRE', KEYS[4], ttl) end
    if redis.call('INCRBY', KEYS[5], est) == est then redis.call('EXPIRE', KEYS[5], ttl) end
    return 'ok'
  LUA

  def initialize(redis: default_redis)
    @redis = redis
  end

  def paused?
    ENV['PLUGENT_LLM_PAUSED'].to_s.strip.casecmp('true').zero? || Plugent::Assistant::LlmControlStore.new.paused?
  end

  def admit!(account_id:, credential_alias:, estimated_tokens:)
    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_paused' if paused?

    tokens = [estimated_tokens.to_i, 1].max
    result = @redis.eval(ADMIT_SCRIPT, keys: rate_keys(account_id, credential_alias), argv: limit_argv(tokens))
    return true if result == 'ok'

    code = result == 'customer_rate_limited' ? 'customer_rate_limited' : 'provider_rate_limited'
    raise Plugent::Assistant::ReplyBudget::Rejected, code
  rescue Redis::BaseError
    # Conservative recovery gate: never allow unlimited provider dispatches when limiter state is unavailable.
    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_rate_limited'
  end

  def record_cooldown(credential_alias:, retry_after_seconds: nil)
    return if credential_alias.blank?

    ttl = (retry_after_seconds || DEFAULT_COOLDOWN_SECONDS).to_i.clamp(1, MAX_COOLDOWN_SECONDS)
    @redis.set(cooldown_key(credential_alias), '1', ex: ttl)
  rescue Redis::BaseError
    nil
  end

  def clear_for_test!(account_id: nil, credential_alias: nil)
    keys = []
    if credential_alias.present?
      digest = alias_digest(credential_alias)
      keys.push("plugent:llm:cooldown:#{digest}", "plugent:llm:cred_rpm:#{digest}", "plugent:llm:cred_tpm:#{digest}")
    end
    keys.push("plugent:llm:shop_rpm:#{account_id}", "plugent:llm:shop_tpm:#{account_id}") if account_id
    @redis.del(*keys) if keys.any?
  end

  private

  def rate_keys(account_id, credential_alias)
    digest = alias_digest(credential_alias)
    [
      cooldown_key(credential_alias),
      "plugent:llm:cred_rpm:#{digest}",
      "plugent:llm:cred_tpm:#{digest}",
      "plugent:llm:shop_rpm:#{account_id}",
      "plugent:llm:shop_tpm:#{account_id}"
    ]
  end

  def limit_argv(tokens)
    [
      tokens,
      env_int('PLUGENT_PROVIDER_RPM_LIMIT', DEFAULT_CREDENTIAL_RPM),
      env_int('PLUGENT_PROVIDER_TPM_LIMIT', DEFAULT_CREDENTIAL_TPM),
      env_int('PLUGENT_SHOP_LLM_RPM_LIMIT', DEFAULT_SHOP_RPM),
      env_int('PLUGENT_SHOP_LLM_TPM_LIMIT', DEFAULT_SHOP_TPM),
      WINDOW_SECONDS
    ]
  end

  def cooldown_key(credential_alias)
    "plugent:llm:cooldown:#{alias_digest(credential_alias)}"
  end

  def alias_digest(credential_alias)
    Digest::SHA256.hexdigest(credential_alias.to_s.presence || 'default_credential')
  end

  def env_int(name, fallback)
    Integer(ENV.fetch(name, fallback.to_s), 10)
  rescue ArgumentError
    fallback
  end

  def default_redis
    Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence)
  end
end
