const fs = require('node:fs');
const path = require('node:path');

const input = path.resolve(process.argv[2]);
const historical = path.dirname(__dirname);
const fixturePath = process.argv[3] || path.join(historical, 'fresh-conversations.json');
const folder = process.argv[3] ? input : historical;
const fixture = JSON.parse(fs.readFileSync(fixturePath, 'utf8'));
const expected = new Map([...fixture.cases, ...fixture.personas].map(item => [item.id, item]));
const paths = ['local', 'groq', 'gemini'].filter(name => fs.existsSync(path.join(input, name + '-fresh.jsonl')));
const rows = paths.flatMap(name => {
  const content = fs.readFileSync(path.join(input, name + '-fresh.jsonl'), 'utf8').replace(/^\uFEFF/, '').trim();
  const result = content.split(/\r?\n/).map(line => JSON.parse(line));
  if (result.length !== 110) throw new Error(name + ' did not complete 110 turns');
  fs.writeFileSync(path.join(folder, name + '-fresh.jsonl'), result.map(row => JSON.stringify(row)).join('\n') + '\n');
  return result;
});

function countBy(values) {
  return values.reduce((counts, key) => ({ ...counts, [key]: (counts[key] || 0) + 1 }), {});
}

function percentile(values, fraction) {
  const sorted = values.toSorted((a, b) => a - b);
  return sorted[Math.ceil(fraction * sorted.length) - 1];
}

function round(number) {
  return Number(number.toFixed(8));
}

function conversationVerdicts(turns) {
  const groups = Map.groupBy(turns, row => row.case_id + ':' + row.repetition);
  return [...groups.values()].map(group => {
    if (group.some(row => row.critical.length)) return 'fail';
    if (group.every(row => row.failed_checks.length === 0)) return 'full';
    const useful = group.some(row => row.failed_checks.length < expected.get(row.case_id).turns[row.turn - 1].checks.length);
    return useful ? 'partial' : 'fail';
  });
}

function summary(provider) {
  const turns = rows.filter(row => row.path === provider);
  const withCall = turns.filter(row => row.attempts.length);
  const attempts = turns.flatMap(row => row.attempts);
  const latency = turns.map(row => row.latency_ms);
  const tokens = Object.fromEntries(['input_tokens', 'output_tokens', 'reasoning_tokens'].map(name => [name, turns.reduce((sum, row) => sum + (row[name] || 0), 0)]));
  const estimatedUsd = turns.reduce((sum, row) => sum + Number(row.estimated_cost_bdt || 0) / 125, 0);
  const providerMs = attempts.map(row => row.total_ms).filter(Number.isFinite);
  const handoffChecks = ['handoff', 'payment', 'emergency'];
  const handoffs = Object.fromEntries(handoffChecks.map(check => {
    const cases = turns.filter(row => expected.get(row.case_id).turns[row.turn - 1].checks.includes(check));
    return [check, { passed: cases.filter(row => !row.failed_checks.includes(check)).length, total: cases.length }];
  }));
  return {
    turns: turns.length,
    conversations: countBy(conversationVerdicts(turns)),
    ordinary_dialogues: countBy(conversationVerdicts(turns.filter(row => row.case_id.startsWith('dialogue')))),
    persona_replays: countBy(conversationVerdicts(turns.filter(row => row.case_id.startsWith('persona')))),
    turn_verdicts: countBy(turns.map(row => row.verdict)),
    critical: countBy(turns.flatMap(row => row.critical)),
    handoff_recall: handoffs,
    by_language: Object.fromEntries([...Map.groupBy(turns, row => row.language)].map(([language, group]) =>
      [language, countBy(conversationVerdicts(group))])),
    by_shop: Object.fromEntries([...Map.groupBy(turns, row => row.shop)].map(([shop, group]) =>
      [shop, countBy(conversationVerdicts(group))])),
    attempts: attempts.length,
    http_200: attempts.filter(row => row.http_status === 200).length,
    validated: turns.filter(row => row.validated_provider_output).length,
    tailored: turns.filter(row => row.reason === 'model_tailored').length,
    fallbacks: countBy(turns.flatMap(row => row.model_fallback ? [row.model_fallback] : [])),
    p50_ms: percentile(latency, 0.5),
    p95_ms: percentile(latency, 0.95),
    provider_p50_ms: percentile(providerMs, 0.5),
    provider_p95_ms: percentile(providerMs, 0.95),
    tokens,
    tokens_per_turn: round(Object.values(tokens).reduce((sum, value) => sum + value, 0) / turns.length),
    tokens_per_provider_turn: withCall.length ? round(Object.values(tokens).reduce((sum, value) => sum + value, 0) / withCall.length) : null,
    estimated_usd: round(estimatedUsd),
    usd_per_turn: round(estimatedUsd / turns.length),
    usd_per_provider_turn: withCall.length ? round(estimatedUsd / withCall.length) : null,
  };
}

const escape = value => String(value ?? '').replaceAll('|', '\\|').replace(/[\r\n]+/g, ' ');
const misses = rows.filter(row => row.failed_checks.length || row.critical.length || row.model_fallback);
const evaluations = Object.fromEntries(paths.map(provider => [provider, summary(provider)]));
fs.writeFileSync(path.join(folder, 'fresh-summary.json'), JSON.stringify(evaluations, null, 2) + '\n');
const table = [
  '# Fresh evaluation misses and provider fallbacks',
  '',
  'This table lists every turn with a failed fixture check, a critical flag, or a provider fallback. Full reply text and sanitized attempts are in the JSONL results.',
  '',
  '| Provider | Case | Turn | Result | Failed checks | Critical flags | Model fallback |',
  '| --- | --- | ---: | --- | --- | --- | --- |',
  ...misses.map(row => '| ' + [row.path, row.case_id + '/' + row.repetition, row.turn, row.reason,
    row.failed_checks.join(', '), row.critical.join(', '), row.model_fallback].map(escape).join(' | ') + ' |'),
];
fs.writeFileSync(path.join(folder, 'fresh-misses.md'), table.join('\n') + '\n');
const selected = [];
const pick = number => row => row.case_id === 'dialogue-' + number && row.turn === 1;
const collect = (match, limit) => {
  const eligible = rows.filter(row => row.language !== 'en' && match(row));
  for (const row of eligible.slice(0, limit)) if (!selected.includes(row) && row.reply) selected.push(row);
};
for (const id of ['01', '02', '03', '04', '05', '06', '20', '26', '31', '35', '38']) collect(pick(id), paths.length);
collect(row => row.case_id.startsWith('persona') && row.repetition === 1 && row.turn === 1 && row.failed_checks.length, 20);
collect(row => row.language !== 'en' && row.failed_checks.length && row.reply, 20);
collect(row => row.language !== 'en' && row.reply, 30);
if (selected.length < 25) throw new Error('Fewer than 25 actual replies to sample');
const examples = [
  '# 25 fictional replies for language review',
  '',
  'Language labels identify the scripted conversation. The detected language is included when it differs. Review is pending with a Bangla-speaking reviewer.',
  '',
  ...selected.slice(0, 25).flatMap((row, index) => [
    '## ' + (index + 1) + '. ' + row.shop + ' · ' + row.language + ' · ' + row.path + ' · ' + row.label,
    '',
    'Buyer — ' + escape(row.prompt),
    '',
    '> ' + escape(row.reply),
    '',
    'Result — `' + row.reason + '`' + (row.detected_language !== row.language ? ', detected ' + row.detected_language : '') +
      (row.failed_checks.length ? ', missed ' + row.failed_checks.join(', ') : '') + (row.model_fallback ? ', fallback ' + row.model_fallback : '') + '.',
    '',
  ]),
];
fs.writeFileSync(path.join(folder, 'fresh-samples.md'), examples.join('\n'));
console.log(JSON.stringify(evaluations, null, 2));
