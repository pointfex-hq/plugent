// Offline join of sanitized host rows and local worker logs. Never echoes raw logs.
const fs = require('node:fs');
function summarize(client, workers) {
  const rows = client.filter(row => row.turn);
  const summaries = client.filter(row => row.summary);
  const waits = new Map();
  for (const row of workers) {
    if (waits.has(row.turn)) throw Error('Duplicate worker record');
    waits.set(row.turn, row.queueMs);
  }
  const joined = rows.map(({turn, conversation, round, elapsedMs}) =>
    ({turn, conversation, round, elapsedMs, queueMs: waits.get(turn)}));
  const complete = joined.length === 100 && new Set(joined.map(r => r.turn)).size === 100 &&
    new Set(joined.map(r => [r.conversation, r.round].join('/'))).size === 100 &&
    joined.every(r => /^[a-f0-9]{64}$/.test(r.turn) && Number.isInteger(r.conversation) &&
      r.conversation >= 1 && r.conversation <= 50 && [1, 2].includes(r.round) &&
      [r.elapsedMs, r.queueMs].every(n => Number.isFinite(n) && n >= 0));
  const percentile = (field, position) => joined.map(r => r[field]).sort((a,b) => a-b)[position-1];
  const firstMeanMs = joined.filter(r => r.round === 1).reduce((s,r) => s+r.elapsedMs, 0)/50;
  const pass = complete && summaries.length === 1 && summaries[0].pass === true &&
    firstMeanMs < 10000 && percentile('elapsedMs', 95) <= 30000;
  return {joined, summary: {pass, complete, firstMeanMs, p50Ms: percentile('elapsedMs', 50),
    p95Ms: percentile('elapsedMs', 95), queueP95Ms: percentile('queueMs', 95)}};
}
module.exports = summarize;
if (require.main === module) {
  const [client, ...logs] = process.argv.slice(2);
  if (!client || !logs.length) throw Error('Supply client NDJSON and worker log(s)');
  const lines = path => fs.readFileSync(path, 'utf8').split(/\r?\n/).filter(Boolean);
  const workers = logs.flatMap(path => lines(path).filter(line => line.includes('P27_WAIT '))
    .map(line => JSON.parse(line.split('P27_WAIT ')[1])));
  const {joined, summary} = summarize(lines(client).map(line => JSON.parse(line)), workers);
  for (const row of joined) console.log(JSON.stringify(row));
  console.log(JSON.stringify(summary));
  if (!summary.pass) process.exitCode = 1;
}
