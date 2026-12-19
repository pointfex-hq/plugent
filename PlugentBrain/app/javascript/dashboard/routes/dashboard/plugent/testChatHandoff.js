const reasons = {
  safety_emergency: {
    en: 'Safety concern. The reply directs the customer to emergency services first.',
    bn: 'নিরাপত্তাজনিত উদ্বেগ। উত্তরে আগে জরুরি সেবায় ফোন করতে বলা হয়েছে।',
  },
  payment_proof: {
    en: 'The owner needs to verify the payment proof.',
    bn: 'পেমেন্টের প্রমাণ মালিককে যাচাই করতে হবে।',
  },
  delivery_zone_unresolved: {
    en: 'The owner needs to check the delivery area.',
    bn: 'ডেলিভারির এলাকা মালিককে যাচাই করতে হবে।',
  },
};

export function handoffText(handoff, locale = 'en') {
  if (handoff?.state !== 'waiting_for_human') return null;
  const language = locale === 'bn' ? 'bn' : 'en';
  const fallback = {
    en: 'The owner needs to review this request.',
    bn: 'মালিককে এই অনুরোধটি দেখতে হবে।',
  };
  const waiting = language === 'bn' ? 'মালিকের অপেক্ষায়' : 'Waiting for a human';
  return {
    title: handoff.reason === 'safety_emergency' ? 'Would hand off' : waiting,
    reason: Object.hasOwn(reasons, handoff.reason)
      ? reasons[handoff.reason][language]
      : fallback[language],
  };
}
