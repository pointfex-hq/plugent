# frozen_string_literal: true

# An operational response, never evidence of a missing shop fact or a human task.
module Plugent::Assistant::FailureFallback
  VERSION = 1
  INTENTS = %w[purchase price availability delivery comparison support general].freeze
  RULES = {
    'support' => /\b(?:complaint|complain|broken|damaged|refund|support)\b|অভিযোগ|নষ্ট|ভাঙা|রিফান্ড|ফেরত/i,
    'purchase' => /\b(?:i\s+(?:want|would\s+like)\s+to\s+(?:buy|purchase|order)|kinte\s+chai|order\s+kor(?:bo|te\s+chai))\b|
                   কিনতে\s*চাই|অর্ডার\s*কর(?:ব|তে\s*চাই)/ix,
    'price' => /\b(?:price|cost|dam|daam)\b|দাম|মূল্য/i,
    'availability' => /\b(?:stock|available|availability)\b|স্টক|পাওয়া\s*যা|পাওয়া\s*যা/i,
    'delivery' => /\b(?:delivery|shipping|deliver|patha(?:n|ben))\b|ডেলিভারি|পাঠাবেন/i,
    'comparison' => /\b(?:compare|comparison|versus|vs)\b|তুলনা/i
  }.freeze
  NEGATION = /\b(?:not|never|don['’]?t|no|na|chai\s+na)\b|না(?:\s|[।.!?]|$)|চাইনি/i
  TEXT = {
    'en' => {
      'purchase' => 'Thanks for your interest in buying. I can’t check your request right now. Please try again shortly.',
      'price' => 'I understand you’re asking about the price. I can’t verify it right now. Please try again shortly.',
      'availability' => 'I can’t verify current stock right now. Please try again shortly.',
      'delivery' => 'I can’t verify delivery information right now. Please try again shortly.'
    },
    'bn' => {
      'purchase' => 'পণ্যটি কিনতে আগ্রহের জন্য ধন্যবাদ। এখন আপনার প্রশ্নটি যাচাই করতে পারছি না। কিছুক্ষণ পরে আবার চেষ্টা করুন।',
      'price' => 'আপনি দাম জানতে চাচ্ছেন বুঝতে পারছি। এখন দাম যাচাই করতে পারছি না। কিছুক্ষণ পরে আবার চেষ্টা করুন।',
      'availability' => 'এখন পণ্যটির বর্তমান স্টক যাচাই করতে পারছি না। কিছুক্ষণ পরে আবার চেষ্টা করুন।',
      'delivery' => 'এখন ডেলিভারির তথ্য যাচাই করতে পারছি না। কিছুক্ষণ পরে আবার চেষ্টা করুন।'
    },
    'banglish' => {
      'purchase' => 'Kinte agroher jonno dhonnobad. Ekhon apnar proshnota check korte parchi na. Ektu pore abar try korun.',
      'price' => 'Apni dam jante chacchen bujhte parchi. Ekhon dam check korte parchi na. Ektu pore abar try korun.',
      'availability' => 'Ekhon bortoman stock check korte parchi na. Ektu pore abar try korun.',
      'delivery' => 'Ekhon delivery-r tottho check korte parchi na. Ektu pore abar try korun.'
    }
  }.freeze

  module_function

  def enabled?
    ENV['PLUGENT_SALES_AWARE_FALLBACK'] == 'true'
  end

  def intent(message)
    text = message.to_s.unicode_normalize(:nfkc)
    RULES.each do |name, pattern|
      next if name == 'purchase' && NEGATION.match?(text)

      return name if pattern.match?(text)
    end
    'general'
  end

  def reply(message:, language:)
    language = 'bn' if language == 'mixed'
    detected = intent(message)
    wording = TEXT.fetch(language, TEXT.fetch('en'))[detected]
    wording ||= Plugent::Assistant::Agent::TerminalPlan::RETRIES.fetch(language, Plugent::Assistant::Agent::TerminalPlan::RETRIES.fetch('en'))
    { intent: detected, text: wording }
  end
end
