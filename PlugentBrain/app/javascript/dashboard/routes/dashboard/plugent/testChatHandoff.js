const reasons = {
  safety_emergency: {
    en: 'Safety concern. The reply directs the customer to emergency services first.',
    bn: 'নিরাপত্তাজনিত উদ্বেগ। উত্তরে আগে জরুরি সেবায় ফোন করতে বলা হয়েছে।',
  },
  payment_proof: {
    en: 'Payment proof needs a staff check.',
    bn: 'পেমেন্টের প্রমাণ একজন কর্মীকে যাচাই করতে হবে।',
  },
  delivery_zone_unresolved: {
    en: 'A staff member needs to check the delivery area.',
    bn: 'ডেলিভারির এলাকা একজন কর্মীকে যাচাই করতে হবে।',
  },
};

export function handoffText(handoff, locale = 'en') {
  if (handoff?.state !== 'waiting_for_human') return null;
  const language = locale === 'bn' ? 'bn' : 'en';
  const fallback = {
    en: 'A staff member needs to review this request.',
    bn: 'একজন কর্মীকে এই অনুরোধটি দেখতে হবে।',
  };
  return {
    title:
      handoff.reason === 'safety_emergency'
        ? 'Would hand off'
        : language === 'bn'
          ? 'কর্মীর অপেক্ষায়'
          : 'Waiting for a human',
    reason: Object.hasOwn(reasons, handoff.reason)
      ? reasons[handoff.reason][language]
      : fallback[language],
  };
}
