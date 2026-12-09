const assert = require('node:assert/strict');
const { chromium } = require('playwright');
const { randomUUID } = require('node:crypto');
const fixtures = JSON.parse(require('node:fs').readFileSync(process.env.PLUGENT_PREVIEW_FIXTURES, 'utf8'));
const root = process.env.PLUGENT_PREVIEW_URL || 'http://127.0.0.1:3336';
const sku = 'P205-' + Date.now();
const blocked = new Set();
const sideEffects = [];
async function session(browser, key, width) {
  const context = await browser.newContext({ serviceWorkers: 'block', viewport: { width, height: 900 } });
  await context.route('**/*', route => {
    const url = new URL(route.request().url());
    if (!['127.0.0.1', 'localhost'].includes(url.hostname)) {
      blocked.add(url.hostname);
      return route.abort();
    }
    if (route.request().method() === 'POST' && /\/(?:messages|orders|bookings)\b/.test(url.pathname)) sideEffects.push(url.pathname);
    return route.continue();
  });
  const page = await context.newPage();
  await page.goto(root + '/app/login');
  await page.getByTestId('email_input').fill(fixtures[key].email);
  await page.getByTestId('password_input').fill(fixtures[key].password);
  const login = button => Promise.all([
    page.waitForResponse(response => new URL(response.url()).pathname === '/auth/sign_in'),
    button.click(),
  ]);
  let [auth] = await login(page.getByTestId('submit_button'));
  if (auth.status() === 409) {
    // This runner only uses dedicated synthetic profiles. Close one old synthetic session.
    [auth] = await login(page.getByRole('button', { name: 'End', exact: true }).last());
  }
  assert.equal(auth.status(), 200, 'synthetic login HTTP status');
  const headers = Object.fromEntries(['access-token', 'client', 'uid', 'token-type'].map(key => [key, auth.headers()[key]]).filter(pair => pair[1]));
  await page.waitForURL(/\/app\/accounts\/\d+/);
  const account = fixtures[key].account_id;
  const api = id => root + '/api/v1/accounts/' + id + '/plugent/';
  return { context, page, headers, account, api, ui: root + '/app/accounts/' + account + '/plugent/test-chat' };
}

async function seed(s, price) {
  const response = await s.context.request.post(s.api(s.account) + 'catalogue', {
    headers: s.headers, data: { name: 'Synthetic Test Chat shirt', sku, kind: 'product', price_mode: 'fixed', price_bdt: price, stock: 4 }
  });
  assert.ok([200, 201].includes(response.status()), 'demo create status: ' + response.status());
}

async function message(s, prompt, number) {
  const { page } = s;
  const current = page.locator('ol > li').nth(number - 1);
  await page.getByRole('textbox', { name: 'Test message' }).fill(prompt);
  const [response] = await Promise.all([
    page.waitForResponse(r => r.request().method() === 'POST' && r.url().endsWith('/test_chat/turns')),
    page.getByRole('button', { name: 'Send test message' }).click(),
  ]);
  assert.equal(response.status(), 202);
  await current.waitFor();
  return { item: current, turn: (await response.json()).data };
}

async function run() {
  const browser = await chromium.launch({ channel: 'msedge', args: ['--disable-background-networking', '--proxy-server=http://127.0.0.1:1'] });
  try {
    const a = await session(browser, 'owner_a', 1440);
    const b = await session(browser, 'owner_b', 360);
    const staff = await session(browser, 'staff', 1010);
    await seed(a, '650.00');
    await seed(b, '820.00');
    for (const [shop, price] of [[a, '650'], [b, '820']]) {
      await shop.page.goto(shop.ui);
      await shop.page.getByRole('heading', { name: 'Test Chat' }).waitFor();
      const { item, turn } = await message(shop, sku + ' price?', 1);
      await item.getByText(new RegExp('Synthetic Test Chat shirt.*৳' + price)).waitFor();
      await item.getByText('What this reply used').click();
      await item.getByText(/Synthetic Test Chat shirt.*revision.*price_bdt/).waitFor();
      assert.ok(await shop.page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), 'viewport overflow');
      shop.turn = turn;
    }
    const foreign = await b.context.request.get(b.api(b.account) + 'test_chat/turns/' + a.turn.turn_id, { headers: b.headers });
    assert.equal(foreign.status(), 404);
    const posted = await staff.context.request.post(staff.api(a.account) + 'test_chat/turns', {
      headers: staff.headers, data: { request_id: randomUUID(), text: sku + ' price?' }
    });
    assert.equal(posted.status(), 403);
    await staff.page.goto(staff.ui);
    assert.equal(await staff.page.getByRole('button', { name: 'Send test message' }).count(), 0);
    const before = await a.context.request.get(a.api(a.account) + 'settings', { headers: a.headers });
    assert.equal(before.status(), 200);
    const { data: old } = await before.json();
    const patch = (revision, fields) => a.context.request.patch(a.api(a.account) + 'settings', {
      headers: a.headers, data: { revision, ...fields },
    });
    const change = await patch(old.revision, { delivery_fee_bdt: '93.00', delivery_fee_inside_dhaka_bdt: null, delivery_fee_outside_dhaka_bdt: null });
    assert.equal(change.status(), 200);
    try {
      const flat = await message(a, 'How much is delivery?', 2);
      await flat.item.getByText(/৳93/).waitFor();
      await flat.item.getByText('What this reply used').click();
      await flat.item.getByText(/delivery_fee_bdt/).waitFor();
    } finally {
      const { data: updated } = await change.json();
      const restored = await patch(updated.revision, {
        delivery_fee_bdt: old.delivery_fee_bdt,
        delivery_fee_inside_dhaka_bdt: old.delivery_fee_inside_dhaka_bdt,
        delivery_fee_outside_dhaka_bdt: old.delivery_fee_outside_dhaka_bdt,
      });
      assert.equal(restored.status(), 200);
    }
    const missing = await message(a, 'Find UNKNOWN-99', 3);
    await missing.item.getByText(/couldn.t find a match/).waitFor();
    await missing.item.getByText('What this reply used').click();
    await missing.item.getByText('This reply used no shop records.').waitFor();
    const payment = await message(a, 'I sent a synthetic bKash payment screenshot.', 4);
    await payment.item.getByText('Waiting for a human').waitFor();
    await payment.item.getByText('Payment proof needs a staff check.').waitFor();
    await a.page.getByRole('button', { name: 'New chat' }).click();
    assert.equal(await a.page.locator('ol > li').count(), 0);
    assert.equal(blocked.size, 0);
    assert.deepEqual(sideEffects, []);
    console.log('PASS desktop and 360px, scoped catalogue sources and prices, foreign and Staff denial, updated published settings, no-match, payment handoff, reset, and no external requests or live sends');
  } finally {
    await browser.close();
  }
}
run().catch(error => { console.error(error.message); process.exitCode = 1; });
