'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { score } = require('./universal-scorecard.cjs');
const rows = ['torve', 'groq'].flatMap(provider =>
  ['agentic','rag5','verified'].map(mode => ({
    provider, mode, caseId: 21, needs: 2, resolved: 2, wrong: 0, calls: 2, providerErrors: 1,
    rejections: 0, fallback: 0, noAnswer: 0, falseReject: 0, latencyMs: 550, promptBytes: 620,
    input: 100, output: 20, cached: null, thinking: null, microBdt: 20000
  })));
test('pairs six cells and preserves unknowns and failed attempts', () => {
  const a = score(rows)['groq/verified'];
  assert.equal(a.bdtPerResolvedNeed, 0.01);
  assert.equal(a.providerErrors, 1);
  assert.equal(a.cached, null);
  assert.equal(score(rows.map(r => ({...r, input:null, microBdt:null})))['torve/agentic'].bdtPerResolvedNeed,null);
});
test('accepts the extended shop and journey IDs within the frozen suite', () => {
  for (const caseId of [61, 185, 310, 311, 350])
    assert.equal(score(rows.map(row => ({...row, caseId})))['torve/rag5'].turns, 1);
  assert.throws(() => score(rows.map(row => ({...row, caseId:351}))));
});
test('rejects unmatched comparisons, duplicate rows, raw data and changed rubrics', () => {
  assert.throws(() => score(rows.slice(1)));
  assert.throws(() => score([...rows,rows[0]]));
  assert.throws(() => score([{...rows[0], text:'fixture'}, ...rows.slice(1)]));
  assert.throws(() => score([{...rows[0], needs:3}, ...rows.slice(1)]));
});

test('requires Agentic and excludes retired comparisons', () => {
  assert.equal(Object.keys(score(rows)).length, 6);
  assert.throws(() => score(rows.filter(row => row.mode !== 'agentic')));
  for (const mode of ['rag3', 'relaxed'])
    assert.throws(() => score([...rows, { ...rows[0], mode }]));
});
