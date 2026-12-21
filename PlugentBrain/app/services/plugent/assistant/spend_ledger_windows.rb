# frozen_string_literal: true

class Plugent::Assistant::SpendLedgerWindows
  DEFAULT_SHOP_DAILY_CAP = 5_000_000
  DEFAULT_SHOP_MONTHLY_CAP = 100_000_000
  DEFAULT_PLATFORM_DAILY_CAP = 50_000_000
  DEFAULT_PLATFORM_MONTHLY_CAP = 1_000_000_000

  def initialize(redis:)
    @redis = redis
  end

  def lock_all!(account_id:, date:, month:)
    platform_daily = find_or_create_locked!(Plugent::LlmPlatformBudget, period_kind: 'daily', period_key: date.iso8601)
    platform_monthly = find_or_create_locked!(Plugent::LlmPlatformBudget, period_kind: 'monthly', period_key: month)
    shop_daily = find_or_create_locked!(Plugent::LlmBudgetWindow, account_id: account_id, period_kind: 'daily', period_key: date.iso8601)
    shop_monthly = find_or_create_locked!(Plugent::LlmBudgetWindow, account_id: account_id, period_kind: 'monthly', period_key: month)
    [platform_daily, platform_monthly, shop_daily, shop_monthly]
  end

  def carry_over_redis!(account_id:, date:, windows:)
    shop_daily = windows[2]
    return if shop_daily.migrated_redis_micro_bdt.positive?

    legacy = read_legacy_redis_spend(account_id, date)
    return unless legacy.positive?

    shop_daily.update!(migrated_redis_micro_bdt: legacy)
    adjust!(windows, legacy, 0)
    ActiveRecord.after_all_transactions_commit { clear_legacy_redis_spend(account_id, date) }
  end

  def enforce_caps!(amount:, windows:)
    platform_daily, platform_monthly, shop_daily, shop_monthly = windows
    check_cap!(platform_daily, amount, :platform_daily, 'platform_quota_exceeded')
    check_cap!(platform_monthly, amount, :platform_monthly, 'platform_quota_exceeded')
    check_cap!(shop_daily, amount, :shop_daily, 'shop_quota_exceeded')
    check_cap!(shop_monthly, amount, :shop_monthly, 'shop_quota_exceeded')
  end

  def adjust!(windows, delta_reserved, delta_settled)
    windows.each do |window|
      next_reserved = [window.reserved_micro_bdt + delta_reserved, 0].max
      next_settled = [window.settled_micro_bdt + delta_settled, 0].max
      window.update!(reserved_micro_bdt: next_reserved, settled_micro_bdt: next_settled)
    end
  end

  # Platform daily totals for the Platform Admin cache-hit figure. Only attempts that reported cached tokens count.
  # Returns the reported cached tokens, or nil.
  def record_cache!(platform_daily, usage)
    cached = Plugent::Assistant::CacheUsage.reported_tokens(usage)
    return unless cached

    platform_daily.update!(cache_reported_input_tokens: platform_daily.cache_reported_input_tokens + usage[:input_tokens],
                           cached_input_tokens: platform_daily.cached_input_tokens + cached)
    cached
  end

  def read_legacy_redis_spend(account_id, date)
    return 0 unless @redis

    @redis.get("plugent:reply:spend:#{account_id}:#{date.iso8601}").to_i
  rescue Redis::BaseError
    0
  end

  def cap(kind)
    case kind
    when :shop_daily
      raw = ENV['PLUGENT_LLM_DAILY_MICRO_BDT'].presence || ENV['PLUGENT_GEMINI_DAILY_MICRO_BDT'].presence || DEFAULT_SHOP_DAILY_CAP
      Integer(raw.to_s, 10)
    when :shop_monthly then Integer(ENV.fetch('PLUGENT_LLM_MONTHLY_MICRO_BDT', DEFAULT_SHOP_MONTHLY_CAP).to_s, 10)
    when :platform_daily then Integer(ENV.fetch('PLUGENT_PLATFORM_DAILY_MICRO_BDT', DEFAULT_PLATFORM_DAILY_CAP).to_s, 10)
    when :platform_monthly then Integer(ENV.fetch('PLUGENT_PLATFORM_MONTHLY_MICRO_BDT', DEFAULT_PLATFORM_MONTHLY_CAP).to_s, 10)
    end
  end

  private

  def check_cap!(window, amount, kind, error_code)
    return if window.reserved_micro_bdt + amount <= cap(kind)

    raise Plugent::Assistant::ReplyBudget::Rejected, error_code
  end

  def find_or_create_locked!(model_klass, attrs)
    row = model_klass.lock('FOR UPDATE').find_by(attrs)
    return row if row

    model_klass.transaction(requires_new: true) { model_klass.create!(attrs) }
    model_klass.lock('FOR UPDATE').find_by!(attrs)
  rescue ActiveRecord::RecordNotUnique
    model_klass.lock('FOR UPDATE').find_by!(attrs)
  end

  def clear_legacy_redis_spend(account_id, date)
    @redis&.del("plugent:reply:spend:#{account_id}:#{date.iso8601}")
  rescue Redis::BaseError
    nil
  end
end
