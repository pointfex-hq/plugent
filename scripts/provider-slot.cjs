'use strict';

const path = require('node:path');
const slots = new Map([
  ['default', ['live.json', null]],
  ['torve', ['torve.json', 'https://api.torveai.com/v1']],
  ['groq', ['groq.json', 'https://api.groq.com/openai/v1']],
  ['groq-backup', ['groq-backup.json', 'https://api.groq.com/openai/v1']],
  ['tokenharbor', ['tokenharbor.json', 'https://tokenharbor.ai/v1']],
]);

function slot(name = 'default') {
  if (!slots.has(name))
    throw Error('Choose default, torve, groq, groq-backup or tokenharbor');
  return slots.get(name);
}

function resolveSlot(dir, name) {
  return path.join(dir, slot(name)[0]);
}

function checkSlot(name, profile) {
  if (['replyMode', 'ragTopK', 'relaxedReplies'].some(key => Object.hasOwn(profile, key))) {
    throw Error('Remove retired reply settings from the selected profile');
  }
  const endpoint = slot(name)[1];
  if (endpoint && profile.baseUrl !== endpoint) throw Error('Unexpected provider endpoint');
  if (typeof profile.apiKey !== 'string' || !/^\S+$/.test(profile.apiKey))
    throw Error('Missing private key');
  if (endpoint && name.startsWith('groq') !== profile.apiKey.startsWith('gsk_'))
    throw Error('Incorrect key type');
}

module.exports = { resolveSlot, checkSlot };
