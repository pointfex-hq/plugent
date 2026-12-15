const test = require('node:test');
const assert = require('node:assert/strict');
const summarize = require('./rehearsal_49_telemetry.cjs');
const client = Array.from({length:100}, (_, i) => ({
  turn: String(i).padStart(64, '0'), conversation: Math.floor(i/2)+1, round: i%2+1, elapsedMs: i+1
}));
const waits = client.map(({turn}) => ({turn, queueMs: 1}));
const rows = [...client, {summary:true, pass:true}];
test('requires a one-to-one join across 50 pairs', () => {
  const result = summarize(rows, waits);
  assert.equal(result.summary.pass, true);
  assert.equal(result.summary.p95Ms, 95);
  assert.equal(summarize(rows, waits.slice(1)).summary.pass, false);
  assert.throws(() => summarize(rows, [...waits, waits[0]]));
  assert.equal(summarize(client, waits).summary.pass, false);
});
test('fails at the first-turn mean limit and above five slow turns', () => {
  const run = fn => summarize([...client.map(fn), rows.at(-1)], waits).summary.pass;
  assert.equal(run(r => ({...r, elapsedMs:10000})), false);
  assert.equal(run((r,i) => ({...r, elapsedMs:i<6 ? 30001 : 1})), false);
  assert.equal(run((r,i) => ({...r, elapsedMs:i<5 ? 30001 : 1})), true);
});
