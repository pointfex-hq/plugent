# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Plugent::Assistant::ProviderRateLimiter do
  let(:redis) { Redis.new(url: ENV.fetch('REDIS_URL', 'redis://127.0.0.1:6379'), password: ENV['REDIS_PASSWORD'].presence) }
  let(:limiter) { described_class.new(redis: redis) }
  let(:cred_alias) { "SYNTHETIC_CRED_#{SecureRandom.hex(6)}" }

  after do
    limiter.clear_for_test!(account_id: 701, credential_alias: cred_alias)
    limiter.clear_for_test!(account_id: 702, credential_alias: cred_alias)
  end

  def with_env(overrides)
    previous = overrides.keys.index_with { |k| ENV.fetch(k, nil) }
    overrides.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
    yield
  ensure
    previous.each { |k, v| v.nil? ? ENV.delete(k) : ENV[k] = v }
  end

  it 'enforces shared credential RPM and TPM bounds across two shops and concurrent workers' do
    with_env('PLUGENT_PROVIDER_RPM_LIMIT' => '2', 'PLUGENT_PROVIDER_TPM_LIMIT' => '5000', 'PLUGENT_SHOP_LLM_RPM_LIMIT' => '5') do
      expect(limiter.admit!(account_id: 701, credential_alias: cred_alias, estimated_tokens: 1000)).to be(true)
      expect(limiter.admit!(account_id: 702, credential_alias: cred_alias, estimated_tokens: 1000)).to be(true)
      expect do
        limiter.admit!(account_id: 702, credential_alias: cred_alias, estimated_tokens: 1000)
      end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_rate_limited')
    end
  end

  it 'applies immediate cooldown without sleeping and blocks while paused' do
    limiter.record_cooldown(credential_alias: cred_alias, retry_after_seconds: 10)
    expect do
      limiter.admit!(account_id: 701, credential_alias: cred_alias, estimated_tokens: 200)
    end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_rate_limited')

    limiter.clear_for_test!(account_id: 701, credential_alias: cred_alias)
    with_env('PLUGENT_LLM_PAUSED' => 'true') do
      expect do
        limiter.admit!(account_id: 701, credential_alias: cred_alias, estimated_tokens: 200)
      end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_paused')
    end
  end

  it 'fails closed when Redis limiter state is unavailable instead of allowing unlimited calls' do
    broken = instance_double(Redis)
    allow(broken).to receive(:eval).and_raise(Redis::CannotConnectError, 'redis down')
    outage_limiter = described_class.new(redis: broken)

    expect do
      outage_limiter.admit!(account_id: 701, credential_alias: cred_alias, estimated_tokens: 500)
    end.to raise_error(Plugent::Assistant::ReplyBudget::Rejected, 'provider_rate_limited')
  end

  it 'blocks malicious tool arguments attempting account_id or shop_id override' do
    registry = Plugent::Assistant::Tools::BusinessTools.default_registry
    account_injection = registry.validate('search_catalogue', { 'query' => 'panjabi', 'account_id' => 999 })
    shop_injection = registry.validate('get_product_details', { 'sku' => 'PNJ-1', 'shop_id' => 999 })

    expect(account_injection.ok?).to be(false)
    expect(account_injection.error).to eq('unexpected_argument')
    expect(shop_injection.ok?).to be(false)
    expect(shop_injection.error).to eq('unexpected_argument')
  end
end
