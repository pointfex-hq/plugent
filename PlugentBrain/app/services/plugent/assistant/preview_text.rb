# frozen_string_literal: true

# Shared input limits and localized failure messages for read-only previews.
module Plugent::Assistant::PreviewText
  MAX_TEXT = 2000
  LANGUAGES = %w[bn banglish en mixed].freeze
  PAYMENT_PROOF = /\b(?:trx|txn)\b|(?:trx|txn|transaction)(?:[\s_-]*(?:id|ref|no\b|number|code)|\s*[:=\#])|
    payment\s+(?:proof|screenshot|receipt|ref|successful|confirmed|sent)|paid\s+(?:via|already)|\bi\s+(?:have\s+)?paid\b|
    পেমেন্ট\s*(?:করেছি|হয়েছে)|ট্রানজেকশন|টাকা\ পাঠি[য়য়]েছি|tk\ pathaisi|taka\ pathaisi/ix

  PAYMENT = /#{PAYMENT_PROOF}|বিকাশ|নগদ|bkash|nagad/i

  RATE_LIMIT_REPLY = {
    'bn' => 'একটু অপেক্ষা করে আবার চেষ্টা করুন।', 'mixed' => 'একটু অপেক্ষা করে আবার চেষ্টা করুন।',
    'banglish' => 'Ektu opekkha kore abar try korun.', 'en' => 'Please wait a moment before sending another request.'
  }.freeze

  FALLBACK_REPLIES = {
    'bn' => 'দুঃখিত, এই মুহূর্তে উত্তরটি নিশ্চিত করতে পারছি না। অনুগ্রহ করে একটু পরে আবার চেষ্টা করুন বা দোকানের মালিকের সাহায্য নিন।',
    'banglish' => 'Dukkhito, ei muhurte uttor ta confirm korte parchi na. Ektu pore abar try korun ba shop owner-er help nin.',
    'en' => 'Sorry, I cannot confirm that right now. Please try again in a moment or ask the shop owner for help.',
    'mixed' => 'দুঃখিত, এই মুহূর্তে এটা confirm করতে পারছি না। একটু পরে আবার try করুন বা shop owner-এর help নিন।'
  }.freeze

  def self.text_encoding?(text)
    text.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(text.encoding) && text.valid_encoding?
  end

  def self.valid_text?(text)
    text_encoding?(text) && text.length.between?(1, MAX_TEXT) && text.exclude?("\0") && text.unicode_normalize(:nfkc).strip.present?
  end

  def self.fallback_reply(language)
    FALLBACK_REPLIES.fetch(language, FALLBACK_REPLIES.fetch('en'))
  end

  def self.extract_history_entry(entry)
    return [entry.role, entry.content] if entry.is_a?(Plugent::Assistant::ProviderContract::Message)
    return [entry[:role] || entry['role'], entry[:content] || entry['content']] if entry.is_a?(Hash)

    [nil, nil]
  end
end
