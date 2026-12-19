import { watch } from 'vue';
import { useI18n } from 'vue-i18n';
import catalogue from 'dashboard/i18n/locale/en/plugentCatalogue.json';
import details from 'dashboard/i18n/locale/en/plugentDetails.json';
import csv from 'dashboard/i18n/locale/en/plugentImport.json';
import setup from 'dashboard/i18n/locale/en/plugentSetup.json';
import testChat from 'dashboard/i18n/locale/en/plugentTestChat.json';
import answerPreview from 'dashboard/i18n/locale/en/plugentAnswerPreview.json';
import bn from './bn.json';

const en = {
  ...catalogue,
  ...details,
  ...csv,
  ...setup,
  ...testChat,
  ...answerPreview,
};

let selectedLanguage = 'en';

export function usePlugentLocale() {
  const i18n = useI18n({
    useScope: 'local',
    inheritLocale: false,
    locale: selectedLanguage,
    fallbackLocale: 'en',
    messages: { en, bn },
  });

  watch(i18n.locale, locale => {
    selectedLanguage = locale;
  });
  return i18n;
}
