'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const path = require('node:path');
const { resolveSlot, checkSlot } = require('./provider-slot.cjs');

test('switches files without overwriting the default or mounting both secrets', () => {
  assert.equal(resolveSlot('private'), path.join('private', 'live.json'));
  for (const name of ['torve', 'groq', 'groq-backup', 'tokenharbor'])
    assert.equal(resolveSlot('private', name), path.join('private', name + '.json'));
  for (const name of ['../live', '', 'unknown', '__proto__']) assert.throws(() => resolveSlot('.', name));
});
test('named slots reject crossed endpoints and missing keys', () => {
  const groq = { baseUrl: 'https://api.groq.com/openai/v1', apiKey: 'gsk_fixture' };
  const torve = { baseUrl: 'https://api.torveai.com/v1', apiKey: 'fixture' };
  const tokenharbor = { baseUrl: 'https://tokenharbor.ai/v1', apiKey: 'thk_fixture' };
  checkSlot('groq-backup', groq);
  checkSlot('torve', torve);
  checkSlot('tokenharbor', tokenharbor);
  assert.throws(() => checkSlot('groq', torve));
  assert.throws(() => checkSlot('torve', groq));
  assert.throws(() => checkSlot('tokenharbor', torve));
  assert.throws(() => checkSlot('groq-backup', { ...groq, apiKey: '' }));
});

test('old profiles require an explicit edit before activating provider access', () => {
  for (const key of ['replyMode', 'ragTopK', 'relaxedReplies'])
    assert.throws(() => checkSlot('default', { apiKey: 'fixture', [key]: false }), /retired/);
  checkSlot('default', { apiKey: 'fixture' });
});
