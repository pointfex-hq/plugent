'use strict';

// Offline only. Accept counts from adjudicated turns, never prompts, keys or replies.
const fs = require('node:fs');
const modes = ['agentic', 'rag5', 'verified'];
const providers = ['torve', 'groq'];
const counts = ['needs', 'resolved', 'wrong', 'calls', 'providerErrors', 'rejections',
  'fallback', 'noAnswer', 'falseReject', 'latencyMs', 'promptBytes'];
const metered = ['input', 'output', 'thinking', 'cached', 'microBdt'];
const allowed = new Set(['provider', 'mode', 'caseId', ...counts, ...metered]);
const valid = n => Number.isSafeInteger(n) && n >= 0;
const sum = (rows, key) => rows.reduce((total, row) => total + row[key], 0);

function score(rows) {
  if (!Array.isArray(rows) || !rows.length) throw Error('Missing observations');
  const groups = new Map();
  const needs = new Map();
  for (const row of rows) {
    if (!row || Object.keys(row).some(key => !allowed.has(key)) ||
        !providers.includes(row.provider) || !modes.includes(row.mode) ||
        !valid(row.caseId) || row.caseId < 1 || row.caseId > 350 ||
        !counts.every(key => valid(row[key])) ||
        !metered.every(key => row[key] === null || valid(row[key])) ||
        !row.needs || row.resolved + row.wrong > row.needs ||
        row.providerErrors > row.calls || row.calls > 4 ||
        (row.cached !== null && (row.input === null || row.cached > row.input)) ||
        [row.fallback, row.noAnswer, row.falseReject].some(n => n > 1) ||
        (row.noAnswer && row.resolved)) throw Error('Invalid observation');
    const group = row.provider + '/' + row.mode;
    if (!groups.has(group)) groups.set(group, new Map());
    if (groups.get(group).has(row.caseId)) throw Error('Duplicate observation');
    if (needs.has(row.caseId) && needs.get(row.caseId) !== row.needs) throw Error('Changed rubric');
    needs.set(row.caseId, row.needs);
    groups.get(group).set(row.caseId, row);
  }
  const report = {};
  for (const provider of providers) for (const mode of modes) {
    const group = provider + '/' + mode;
    const sample = [...(groups.get(group)?.values() || [])];
    if (sample.length !== needs.size) throw Error('Incomplete paired run');
    const n = sample.length;
    const t = Object.fromEntries(counts.map(key => [key, sum(sample, key)]));
    const usage = Object.fromEntries(metered.map(key =>
      [key, sample.some(row => row[key] === null) ? null : sum(sample, key)]));
    const times = sample.map(row => row.latencyMs).sort((a,b) => a-b);
    report[group] = { turns: n, ...t, ...usage,
      missingUsage: sample.filter(row => row.input === null || row.output === null).length,
      unpriced: sample.filter(row => row.microBdt === null).length,
      coverage: t.resolved / t.needs, wrongRate: t.wrong / t.needs,
      p50Ms: times[Math.ceil(n * 0.5) - 1], p95Ms: times[Math.ceil(n * 0.95) - 1],
      bdtPerResolvedNeed: usage.microBdt === null || !t.resolved ? null : usage.microBdt / 1e6 / t.resolved };
  }
  return report;
}
module.exports = { score };
if (require.main === module) {
  try { console.log(JSON.stringify(score(JSON.parse(fs.readFileSync(0, 'utf8'))), null, 2)); }
  catch { console.error('Expected complete paired numeric observations.'); process.exitCode = 1; }
}
