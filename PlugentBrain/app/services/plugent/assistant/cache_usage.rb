# frozen_string_literal: true

# Prompt-cache accounting (docs/SEARCH-AND-CACHING-PLAN.md A6): settled cost of reused prompt tokens, and today's
# figure for Platform Admin. The figure reads only the platform daily window through the super_admin read policy,
# never a shop's ledger. Reservations stay at the full input rate in ProviderPricing.
module Plugent::Assistant::CacheUsage
  LOCALES = %w[en bn].freeze
  # Platform Admin copy. Rails I18n does not enable bn, so the Plugent pattern of per-language strings applies.
  COPY = {
    'en' => {
      title: 'Prompt cache today',
      date: 'Date: %<date>s (Bangladesh time)',
      hit_rate: '%<percent>d%% of reported prompt tokens were reused from the provider cache (%<cached>s of %<reported>s).',
      not_reported: 'No provider has reported cached prompt tokens today.',
      pricing: 'Spend is reserved at the full input rate. Settled spend charges reused tokens at the profile\'s ' \
               'cached input rate, or the full rate when none is set.'
    },
    'bn' => {
      title: 'আজকের প্রম্পট ক্যাশ',
      date: 'তারিখ: %<date>s (বাংলাদেশ সময়)',
      hit_rate: 'জানানো প্রম্পট টোকেনের %<percent>d%% প্রোভাইডারের ক্যাশ থেকে পুনর্ব্যবহৃত হয়েছে (%<reported>sটির মধ্যে %<cached>sটি)।',
      not_reported: 'আজ কোনো প্রোভাইডার ক্যাশ থেকে পুনর্ব্যবহৃত প্রম্পট টোকেন জানায়নি।',
      pricing: 'খরচ পুরো ইনপুট রেটে আগে থেকে সংরক্ষণ করা হয়। চূড়ান্ত হিসাবে পুনর্ব্যবহৃত টোকেন প্রোফাইলের ' \
               'ক্যাশড ইনপুট রেটে ধরা হয়, রেট না থাকলে পুরো রেটে।'
    }
  }.freeze

  Today = Data.define(:date, :reported_input_tokens, :cached_input_tokens) do
    # Whole percent of reported prompt tokens reused from the provider cache. Nil when nothing was reported.
    def percent
      return if reported_input_tokens.zero?

      ((cached_input_tokens * 100.0) / reported_input_tokens).round
    end

    # Title, figure and pricing lines for the requested page language.
    def lines(locale)
      copy = COPY.fetch(LOCALES.include?(locale) ? locale : 'en')
      figure = if percent
                 format(copy[:hit_rate], percent: percent, cached: cached_input_tokens.to_fs(:delimited),
                                         reported: reported_input_tokens.to_fs(:delimited))
               else
                 copy[:not_reported]
               end
      { title: copy[:title], date: format(copy[:date], date: date.iso8601), figure: figure, pricing: copy[:pricing] }
    end
  end

  module_function

  # Cached input tokens only when the provider reported a count within the input tokens. Otherwise nil, and
  # every input token settles at the full input rate.
  def reported_tokens(usage)
    cached = usage[:cached_input_tokens]
    input = usage[:input_tokens]
    cached if cached.is_a?(Integer) && input.is_a?(Integer) && cached.between?(0, input)
  end

  # A cached rate above the input rate is treated like a missing price. Profiles check this too, but a ledger
  # profile rebuilt from adapter meta has not been through that check.
  def check_rate!(profile, rates)
    cached = profile.try(:cached_input_rate_usd_per_m)
    return if cached.nil? || cached <= rates.first

    raise Plugent::Assistant::ReplyBudget::Rejected, 'provider_pricing_unconfigured'
  end

  # Settled micro-USD for one attempt, using the rates snapshotted on it. Without a cached rate, cached tokens
  # cost the full input rate.
  def settled_microusd(attempt, input, output, thinking, usage)
    cached = reported_tokens(usage) || 0
    cached_rate = attempt.cached_input_rate_usd_per_m || attempt.input_rate_usd_per_m
    (attempt.input_rate_usd_per_m * (input - cached)) + (cached_rate * cached) +
      (attempt.output_rate_usd_per_m * (output + thinking))
  end

  def today(clock: -> { Time.current })
    date = clock.call.in_time_zone(Plugent::Assistant::SpendLedger::TIMEZONE).to_date
    row = Plugent::Assistant::LlmControlStore.new.with_control_tx(role: 'super_admin') do
      Plugent::LlmPlatformBudget.where(period_kind: 'daily', period_key: date.iso8601)
                                .pick(:cache_reported_input_tokens, :cached_input_tokens)
    end
    reported, cached = row || [0, 0]
    Today.new(date: date, reported_input_tokens: reported, cached_input_tokens: cached)
  end
end
