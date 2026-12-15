const { readFile } = require('node:fs/promises');
const { basename, dirname, extname, resolve } = require('node:path');
const { randomUUID, createHash } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { performance } = require('node:perf_hooks');

const [mode, baseUrl, ownerFile, manifestPath] = process.argv.slice(2);
const timeoutMs = 45_000;
const mime = { '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png', '.webp': 'image/webp' };

async function request(path, options, expected) {
  const response = await fetch(new URL(path, baseUrl), {
    ...options, redirect: 'error', signal: AbortSignal.timeout(timeoutMs),
  });
  const statuses = Array.isArray(expected) ? expected : [expected];
  if (!statuses.includes(response.status)) throw new Error(path + ' returned HTTP ' + response.status);
  return response;
}

async function authenticate(owner) {
  if (!owner.email.endsWith('.invalid') && !owner.email.endsWith('.test')) throw new Error('Use a fictional Owner login');
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const response = await request('/auth/sign_in', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ email: owner.email, password: owner.password }),
    }, [200, 429]);
    if (response.status === 429) {
      const retry = response.headers.get('retry-after');
      if (attempt === 2 || !/^\d{1,3}$/.test(retry ?? '') || Number(retry) > 900) {
        throw new Error('Login throttled; wait for the rate limit before retrying the acceptance run');
      }
      console.error(JSON.stringify({ event: 'login_rate_limit', retryAfterSeconds: Number(retry) }));
      await response.body?.cancel();
      await delay(Number(retry) * 1000 + 250);
      continue;
    }
    const headers = Object.fromEntries(['uid', 'client', 'access-token', 'token-type'].map(key => [key, response.headers.get(key)]));
    if (!headers['access-token'] || !Number.isSafeInteger(owner.accountId)) throw new Error('Expected an authenticated fictional Owner');
    return { headers, path: '/api/v1/accounts/' + owner.accountId + '/plugent/test_chat/turns' };
  }
}

async function turn(owner, text, photoPath, previewSession) {
  const started = performance.now();
  const fields = { request_id: randomUUID(), text };
  if (previewSession) fields.preview_session_id = previewSession;
  let body = JSON.stringify(fields);
  let headers = { ...owner.headers, 'Content-Type': 'application/json' };
  if (photoPath) {
    const type = mime[extname(photoPath).toLowerCase()];
    if (!type) throw new Error('Expected a supported image extension');
    body = new FormData();
    for (const [key, value] of Object.entries(fields)) body.append(key, value);
    body.append('photo', new Blob([await readFile(photoPath)], { type }), basename(photoPath));
    headers = owner.headers;
  }
  const posted = await request(owner.path, { method: 'POST', headers, body }, 202);
  const queued = (await posted.json()).data;
  if (!queued.turn_id) throw new Error('Accepted turn is missing its ID');
  while (performance.now() - started < timeoutMs) {
    const status = await request(owner.path + '/' + queued.turn_id, { headers: owner.headers }, 200);
    const result = (await status.json()).data;
    if (result.status === 'completed') {
      if (!result.preview_session_id || result.turn_id !== queued.turn_id) throw new Error('Mismatched preview turn');
      return { ...result, elapsedMs: Math.round(performance.now() - started) };
    }
    if (result.status === 'failed' || result.status === 'cancelled') throw new Error('Preview did not complete');
    await delay(250);
  }
  throw new Error('Preview timed out');
}

function percentile(values, fraction) {
  return values.toSorted((a, b) => a - b)[Math.ceil(values.length * fraction) - 1];
}

function wilson(passed, total) {
  const z = 1.96;
  const proportion = passed / total;
  const denominator = 1 + z ** 2 / total;
  const center = (proportion + z ** 2 / (2 * total)) / denominator;
  const margin = z * Math.sqrt((proportion * (1 - proportion) + z ** 2 / (4 * total)) / total) / denominator;
  return [Math.max(0, center - margin), Math.min(1, center + margin)].map(value => Number(value.toFixed(4)));
}

async function scorePhotos(owners) {
  const manifest = JSON.parse(await readFile(manifestPath, 'utf8'));
  const cases = manifest.cases;
  if (!Array.isArray(cases) || !cases.length || new Set(cases.map(row => row.id)).size !== cases.length) {
    throw new Error('Photo manifest requires unique case IDs');
  }
  for (const row of cases) {
    const eligible = manifest.eligibleByOwner[row.owner];
    if (!owners[row.owner] || !Array.isArray(eligible) || !Array.isArray(row.expected) || row.expected.some(sku => !eligible.includes(sku))) {
      throw new Error('Unknown Owner or invalid eligibility for ' + row.id);
    }
    if (row.caption != null && (typeof row.caption !== 'string' || row.caption.trim())) {
      throw new Error('Visual photo acceptance requires caption-free cases; score SKU or caption lookup separately');
    }
  }
  const positiveCount = cases.filter(row => row.expected.length > 0).length;
  if (cases.length !== 240 || positiveCount !== 120) {
    throw new Error('Photo acceptance requires exactly 120 positive and 120 negative cases');
  }
  const gapMs = manifest.intervalMs ?? 12_500;
  if (!Number.isSafeInteger(gapMs) || gapMs < 0) throw new Error('Photo interval must be a nonnegative integer');
  const signed = new Map();
  const rows = [];
  for (const row of cases) {
    const eligible = manifest.eligibleByOwner[row.owner];
    if (!signed.has(row.owner)) signed.set(row.owner, await authenticate(owners[row.owner]));
    const result = await turn(signed.get(row.owner), row.caption ?? '', resolve(dirname(manifestPath), row.file));
    if (!['photo_candidates', 'photo_no_match'].includes(result.reason_code)) {
      throw new Error('Photo case ' + row.id + ' was not scored: ' + result.reason_code);
    }
    const skus = (result.cards ?? []).map(card => card.sku);
    const positive = row.expected.length > 0;
    const rank = skus.findIndex(sku => row.expected.includes(sku)) + 1;
    const ineligible = skus.filter(sku => !eligible.includes(sku));
    const valid = ineligible.length === 0 && skus.length <= 3 && new Set(skus).size === skus.length;
    const entry = { id: row.id, shop: row.owner, group: row.group, positive, skus, rank, valid,
      elapsedMs: result.elapsedMs, reason: result.reason_code };
    console.log(JSON.stringify(entry));
    rows.push(entry);
    if (rows.length < cases.length) await delay(gapMs);
  }
  const positives = rows.filter(row => row.positive);
  const negatives = rows.filter(row => !row.positive);
  const found = positives.filter(row => row.rank > 0).length;
  const accepted = negatives.filter(row => row.skus.length).length;
  const invalid = rows.filter(row => !row.valid).length;
  const ready = positives.length === 120 && negatives.length === 120;
  const pass = ready && found / positives.length >= 0.85 && accepted / negatives.length <= 0.05 && invalid === 0;
  const times = rows.map(row => row.elapsedMs);
  console.log(JSON.stringify({ summary: true, positives: positives.length, negatives: negatives.length, found, accepted, invalid,
    recallInterval: positives.length ? wilson(found, positives.length) : null,
    falseAcceptanceInterval: negatives.length ? wilson(accepted, negatives.length) : null,
    p50Ms: percentile(times, 0.50), p95Ms: percentile(times, 0.95), pass }));
  if (!pass) process.exitCode = 1;
}

async function measureHost(owners) {
  const input = Object.values(owners);
  if (input.length !== 50 || new Set(input.map(owner => owner.email)).size !== 50 || new Set(input.map(owner => owner.accountId)).size < 2) {
    throw new Error('Host check needs 50 separate fictional Owner logins across at least two shops');
  }
  const sessions = [];
  for (const owner of input) {
    if (!owner.sku || typeof owner.expectedPrice !== 'string') throw new Error('Host fixture needs a visible SKU and expected price');
    sessions.push(await authenticate(owner));
  }
  const rows = await Promise.allSettled(sessions.map(async (owner, index) => {
    const fixture = input[index];
    const first = await turn(owner, 'What is the price of ' + fixture.sku + '?');
    const second = await turn(owner, 'What is the price of this item again?', undefined, first.preview_session_id);
    for (const result of [first, second]) {
      const values = [...(result.reply_text ?? '').matchAll(/৳\s*([\d,]+(?:\.\d{1,2})?)/g)];
      if (result.outcome !== 'answer' || !values.length || !values.every(match => Number(match[1].replaceAll(',', '')) === Number(fixture.expectedPrice))) {
        throw new Error('Incorrect scoped price for conversation ' + (index + 1));
      }
    }
    if (process.env.PLUGENT_HOST_TELEMETRY === '1') {
      [first, second].forEach((row, round) => console.log(JSON.stringify({
        turn: createHash('sha256').update(row.turn_id).digest('hex'),
        conversation: index + 1, round: round + 1, elapsedMs: row.elapsedMs,
      })));
    }
    return [first.elapsedMs, second.elapsedMs];
  }));
  const failed = rows.filter(row => row.status === 'rejected');
  const values = rows.filter(row => row.status === 'fulfilled').flatMap(row => row.value);
  const firstReplies = rows.filter(row => row.status === 'fulfilled').map(row => row.value[0]);
  const firstMeanMs = firstReplies.length ? Math.round(firstReplies.reduce((sum, value) => sum + value, 0) / firstReplies.length) : null;
  const within30s = values.filter(value => value <= 30_000).length;
  const pass = failed.length === 0 && firstMeanMs < 10_000 && within30s >= 95;
  console.log(JSON.stringify({ summary: true, conversations: input.length, successfulTurns: values.length, failedConversations: failed.length,
    firstMeanMs, within30s, p50Ms: percentile(values, 0.50), p95Ms: percentile(values, 0.95), pass }));
  for (const row of failed) console.error(row.reason.message);
  if (!pass) process.exitCode = 1;
}

(async () => {
  if (!['photos', 'host'].includes(mode) || !ownerFile || (mode === 'photos' && !manifestPath)) {
    throw new Error('usage: node verify-preview.cjs photos|host <loopback URL> <fictional Owners JSON> [photo manifest JSON]');
  }
  if (!['localhost', '127.0.0.1', '[::1]'].includes(new URL(baseUrl).hostname)) throw new Error('Use isolated staging through a loopback URL');
  const owners = JSON.parse(await readFile(ownerFile, 'utf8'));
  if (mode === 'photos') await scorePhotos(owners);
  else await measureHost(owners);
})().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
