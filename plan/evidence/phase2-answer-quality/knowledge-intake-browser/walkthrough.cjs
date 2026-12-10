const assert = require('node:assert/strict');
const fs = require('node:fs');
const { randomBytes } = require('node:crypto');
const { chromium, request } = require('playwright-core');

const credentials = JSON.parse(fs.readFileSync(process.env.PLUGENT_BROWSER_FIXTURES, 'utf8'));
const output = process.env.PLUGENT_BROWSER_EVIDENCE;
const local = process.env.PLUGENT_BROWSER_ORIGIN || 'http://127.0.0.1:3366';
const rails = process.env.PLUGENT_BROWSER_RAILS || 'http://127.0.0.1:3356';

async function run(browser, width) {
  const fixture = credentials[width];
  const auth = await request.newContext({ baseURL: rails });
  const signed = await auth.post('/auth/sign_in', { data: { email: fixture.email, password: fixture.password } });
  assert.equal(signed.status(), 200, 'fictional Owner login');
  const headers = Object.fromEntries(Object.entries(signed.headers()).filter(([key]) => ['uid', 'client', 'access-token', 'token-type'].includes(key)));
  await auth.dispose();

  const context = await browser.newContext({ viewport: { width, height: 900 }, serviceWorkers: 'block' });
  const blocked = new Set();
  let customerSends = 0;
  await context.addInitScript(value => { window.fictionalOwnerHeaders = value; }, headers);
  await context.route('**/*', route => {
    const url = new URL(route.request().url());
    if (url.origin !== local) { blocked.add(url.origin); return route.abort(); }
    if (route.request().method() === 'POST' && /\/(messages|orders|bookings)\b/.test(url.pathname)) customerSends++;
    return route.continue();
  });
  const page = await context.newPage();
  const marker = 'Amber booklet ' + randomBytes(3).toString('hex');
  const app = `${local}/.phase2-browser-scratch/index.html#/accounts/${fixture.accountId}/plugent/`;
  try {
    await page.goto(app + 'setup');
    const intake = page.getByRole('region', { name: 'Review pasted knowledge' });
    const paragraph = `P2-DHK-TAN দাম ৳৯৯৯. DEMO-818 দাম সাতশ, dictation uncertain. ${marker}: receipt photocopy is allowed. Eid offer ends next Friday maybe. Kena dam 230 from fictional vendor.`;
    await intake.getByRole('textbox', { name: /Paste or dictate/ }).fill(paragraph);
    const [suggestions] = await Promise.all([
      page.waitForResponse(r => r.request().method() === 'POST' && r.url().endsWith('/knowledge/suggestions')),
      intake.getByRole('button', { name: 'Review entries manually' }).click(),
    ]);
    const rows = (await suggestions.json()).data;
    assert.equal(rows.length, 5);
    assert.ok(rows.every(row => row.active === false));
    assert.equal(rows.filter(row => row.private_entry).length, 1);
    assert.equal(rows.filter(row => row.timed_offer).length, 1);
    assert.equal(await intake.locator('mark').filter({ hasText: 'সাতশ' }).count(), 1);
    await intake.getByText(/differs from the selected catalogue item/).waitFor();
    const timed = intake.locator('form').filter({ hasText: /next Friday/ });
    assert.equal(await timed.locator('input[type=datetime-local]').getAttribute('required'), '');
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'viewport overflow');
    await intake.screenshot({ path: `${output}/knowledge-review-${width}.png`, animations: 'disabled' });
    const policy = intake.locator('form').filter({ hasText: marker });
    await policy.getByRole('textbox', { name: 'Business information' }).fill(`${marker}: a photocopy of the receipt is accepted.`);
    const [published] = await Promise.all([
      page.waitForResponse(r => r.request().method() === 'POST' && r.url().endsWith('/knowledge')),
      policy.getByRole('button', { name: 'Approve and publish' }).click(),
    ]);
    assert.equal(published.status(), 201);
    await page.goto(app + 'test-chat');
    async function ask(question, reply) {
      await page.getByRole('textbox', { name: 'Test message' }).fill(question);
      const [request] = await Promise.all([
        page.waitForResponse(r => r.request().method() === 'POST' && r.url().endsWith('/test_chat/turns')),
        page.getByRole('button', { name: 'Send test message' }).click(),
      ]);
      assert.equal(request.status(), 202);
      await page.getByText(reply).first().waitFor();
    }
    await ask(marker + '?', /photocopy of the receipt is accepted/);
    await ask('P2-DHK-TAN price?', /৳635/);
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'Test Chat viewport overflow');
    await page.screenshot({ path: `${output}/knowledge-test-chat-${width}.png`, fullPage: true, animations: 'disabled' });
    assert.equal(customerSends, 0);
    console.log(JSON.stringify({ width, drafts: rows.length, approved: 1, verifiedSavedPrice: true, customerSends, blocked: blocked.size, pass: true }));
  } finally {
    await context.close();
  }
}

(async () => {
  const browser = await chromium.launch({
    executablePath: process.env.PLUGENT_BROWSER_EDGE,
    args: ['--disable-background-networking', '--disable-crash-reporter', '--proxy-server=http://127.0.0.1:1'],
  });
  try {
    for (const width of [1440, 360]) await run(browser, width);
  } finally {
    await browser.close();
  }
})().catch(error => { console.error(error.message); process.exitCode = 1; });
