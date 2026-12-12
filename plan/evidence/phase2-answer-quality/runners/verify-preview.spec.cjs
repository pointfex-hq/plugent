const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createServer } = require('node:http');
const { mkdtemp, writeFile, rm } = require('node:fs/promises');
const { tmpdir } = require('node:os');
const { join } = require('node:path');
const { execFile } = require('node:child_process');
const { promisify } = require('node:util');

const run = promisify(execFile);

async function checkLogin(t, retryHeader, throttles, { caption = '', count = 240, positives = 120, wrongCards = false } = {}) {
  const scratch = await mkdtemp(join(tmpdir(), 'plugent-runner-'));
  let logins = 0;
  let uploads = 0;
  const server = createServer((req, res) => {
    req.resume();
    res.setHeader('Content-Type', 'application/json');
    if (req.url === '/auth/sign_in') {
      logins += 1;
      if (logins <= throttles) {
        res.writeHead(429, { 'Retry-After': retryHeader });
        res.end('{}');
        return;
      }
      res.setHeader('access-token', 'fictional-session-token');
    } else if (req.method === 'POST') {
      uploads += 1;
      res.writeHead(202);
    }
    const positive = uploads <= 120;
    res.end(JSON.stringify({ data: {
      turn_id: 'fictional-turn', preview_session_id: 'fictional-preview', status: 'completed',
      reason_code: positive ? 'photo_candidates' : 'photo_no_match',
      cards: positive ? [{ sku: wrongCards ? 'WRONG-SHOP-01' : 'SKU-001' }] : [],
    } }));
  });
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  t.after(async () => {
    await new Promise(resolve => server.close(resolve));
    await rm(scratch, { recursive: true, force: true });
  });
  await writeFile(join(scratch, 'owners.json'), JSON.stringify({ shop: {
    email: 'owner@example.invalid', password: 'private-fictional-password', accountId: 1,
  } }));
  await writeFile(join(scratch, 'photos.json'), JSON.stringify({
    intervalMs: 0,
    eligibleByOwner: { shop: ['SKU-001'] },
    cases: Array.from({ length: count }, (_, index) => ({
      id: `case-${index}`, owner: 'shop', expected: index < positives ? ['SKU-001'] : [], file: 'query.png', caption,
    })),
  }));
  await writeFile(join(scratch, 'query.png'), 'fixture');
  try {
    const output = await run(process.execPath, [join(__dirname, 'verify-preview.cjs'), 'photos',
      `http://127.0.0.1:${server.address().port}`, join(scratch, 'owners.json'), join(scratch, 'photos.json')]);
    return { ...output, logins, code: 0 };
  } catch (error) {
    return { stdout: error.stdout, stderr: error.stderr, logins, code: error.code };
  }
}

test('respects login Retry-After before measuring preview work', async t => {
  const result = await checkLogin(t, '0', 1);
  assert.equal(result.code, 0);
  assert.equal(result.logins, 2);
  assert.match(result.stdout, /"reason":"photo_no_match"/);
  assert.doesNotMatch(result.stderr, /fictional-session-token|private-fictional-password/);
});

test('rejects malformed retry instructions instead of retrying immediately', async t => {
  const result = await checkLogin(t, 'invalid', 1);
  assert.equal(result.code, 1);
  assert.equal(result.logins, 1);
  assert.match(result.stderr, /Login throttled/);
});

test('bounds repeated login throttling', async t => {
  const result = await checkLogin(t, '0', 4);
  assert.equal(result.code, 1);
  assert.equal(result.logins, 3);
});

test('does not count a caption lookup as independent visual accuracy', async t => {
  const result = await checkLogin(t, '0', 0, { caption: 'SKU-001' });
  assert.equal(result.code, 1);
  assert.equal(result.logins, 0);
  assert.match(result.stderr, /caption-free/);
});

test('rejects incomplete photo acceptance before any authentication', async t => {
  const result = await checkLogin(t, '0', 0, { count: 239 });
  assert.equal(result.code, 1);
  assert.equal(result.logins, 0);
  assert.match(result.stderr, /exactly 120 positive and 120 negative/);
});

test('rejects an unbalanced photo acceptance set', async t => {
  const result = await checkLogin(t, '0', 0, { positives: 121 });
  assert.equal(result.code, 1);
  assert.equal(result.logins, 0);
});

test('fails the process when candidate eligibility or accuracy fails', async t => {
  const result = await checkLogin(t, '0', 0, { wrongCards: true });
  assert.equal(result.code, 1);
  assert.match(result.stdout, /"pass":false/);
});
