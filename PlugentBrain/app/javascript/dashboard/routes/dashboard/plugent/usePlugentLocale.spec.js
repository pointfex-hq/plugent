import { describe, it, expect } from 'vitest';
import catalogue from 'dashboard/i18n/locale/en/plugentCatalogue.json';
import details from 'dashboard/i18n/locale/en/plugentDetails.json';
import csv from 'dashboard/i18n/locale/en/plugentImport.json';
import setup from 'dashboard/i18n/locale/en/plugentSetup.json';
import testChat from 'dashboard/i18n/locale/en/plugentTestChat.json';
import answerPreview from 'dashboard/i18n/locale/en/plugentAnswerPreview.json';
import bn from './bn.json';

function placeholders(message) {
  return (message.match(/\{\w+\}/g) || []).sort();
}

function compareMessages(source, target, path) {
  Object.entries(source).forEach(([key, value]) => {
    const name = [path, key].join('.');
    if (typeof value === 'string') {
      expect(target[key], name).toBeTypeOf('string');
      expect(target[key].trim(), name).not.toBe('');
      expect(placeholders(target[key]), name).toEqual(placeholders(value));
    } else {
      compareMessages(value, target[key], name);
    }
  });
}

describe('Plugent translations', () => {
  it('covers every English message and preserves substitutions in Bangla', () => {
    compareMessages(
      {
        ...catalogue,
        ...details,
        ...csv,
        ...setup,
        ...testChat,
        ...answerPreview,
      },
      bn,
      'Plugent'
    );
  });
});
