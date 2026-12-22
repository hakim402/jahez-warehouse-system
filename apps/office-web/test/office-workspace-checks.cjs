const assert = require('node:assert/strict');
const { randomBytes, randomUUID } = require('node:crypto');

const endpoint = '/auth/workspace';
const options = { status: 201 };

async function checkOfficeWorkspace(api, fixture, pool) {
  const { warehouse, unassigned, password } = fixture;
  const installationId = randomUUID();
  const [owner, worker, other] = await Promise.all(['0001', '0003', '0004'].map(phone =>
    api('/auth/login', { ...options, json: { phone, password, deviceId: phone === '0001' ? installationId : randomUUID() } })));
  const second = await api('/auth/login', { ...options, json: { phone: '0006', password } });
  const ownerToken = owner.accessToken;
  const read = token => api(endpoint, { token });
  const patch = (token, json, status = 200) => api(endpoint, { token, json, method: 'PATCH', status });
  await api(endpoint, { status: 401 });
  await api(endpoint, { token: worker.accessToken, status: 403 });
  await patch(worker.accessToken, { language: 'ar' }, 403);

  const before = await read(ownerToken);
  assert.ok(before.warehouses.some(item => item.id === warehouse));
  const foreignWarehouse = (await read(other.accessToken)).warehouses[0].id;
  await patch(ownerToken, { defaultWarehouseId: foreignWarehouse }, 403);
  await patch(second.accessToken, { defaultWarehouseId: warehouse }, 403);
  await patch(ownerToken, { startPage: 'https://example.test/' }, 400);
  await patch(ownerToken, { language: 'invalid' }, 400);
  await patch(ownerToken, { browserAlerts: 'false' }, 400);
  await patch(ownerToken, { defaultWarehouseId: 'invalid' }, 400);
  const prefs = { defaultWarehouseId: warehouse, startPage: 'inbox', language: 'zh-Hans', browserAlerts: true };
  await Promise.all([
    patch(ownerToken, { defaultWarehouseId: warehouse, startPage: 'inbox' }),
    patch(ownerToken, { language: 'zh-Hans', browserAlerts: true }),
  ]);
  assert.deepEqual(await read(ownerToken), { ...before, ...prefs });
  const newSession = await api('/auth/login', { ...options, json: { phone: '0001', password } });
  assert.deepEqual(await read(newSession.accessToken), { ...before, ...prefs });
  assert.equal((await read(second.accessToken)).language, null);
  assert.equal((await read(other.accessToken)).defaultWarehouseId, null);

  await patch(second.accessToken, { defaultWarehouseId: unassigned });
  await pool.query('DELETE FROM memberships WHERE user_id = $1 AND warehouse_id = $2', [second.user.id, unassigned]);
  const lost = await read(second.accessToken);
  assert.deepEqual(lost.warehouses, []);
  assert.equal(lost.defaultWarehouseId, null);
  await patch(second.accessToken, { defaultWarehouseId: unassigned }, 403);

  // A current worker-document notice exercises the provider target gate without sending a push.
  const { rows: [file] } = await pool.query(
    `INSERT INTO files (tenant_id, warehouse_id, upload_id, purpose, provider, object_key, content_type, size_bytes, sha256, uploaded_by)
     VALUES ($1, $2, $3, 'delivery_note', 'local', $4, 'image/png', 1, $5, $6) RETURNING id`,
    [owner.user.tenantId, warehouse, randomUUID(), 'synthetic-test', '0'.repeat(64), worker.user.id],
  );
  const { rows: [notice] } = await pool.query(
    `INSERT INTO staff_notifications (tenant_id, warehouse_id, recipient_id, recipient_role, kind, revision, file_id)
     VALUES ($1, $2, $3, 'owner', 'worker_document', 1, $4) RETURNING id`,
    [owner.user.tenantId, warehouse, owner.user.id, file.id],
  );
  await api('/staff/push', { method: 'PUT', token: ownerToken, json: {
    provider: 'web', installationId, target: { endpoint: 'https://fcm.googleapis.com/fcm/send/' + randomUUID(),
      keys: { p256dh: randomBytes(65).toString('base64url'), auth: randomBytes(16).toString('base64url') } },
  } });
  const targets = () => pool.query('SELECT * FROM staff_push_targets($1)', [notice.id]);
  assert.equal((await targets()).rowCount, 1);
  await patch(ownerToken, { browserAlerts: false });
  assert.equal((await targets()).rowCount, 0);
  assert.equal((await api('/staff/inbox/' + notice.id, { token: ownerToken })).id, notice.id);
  await patch(ownerToken, { browserAlerts: null, language: null, startPage: null, defaultWarehouseId: null });
  assert.equal((await targets()).rowCount, 1);
  console.log('PASS workspace preferences, concurrent partial updates, device and tenant isolation, removed membership, and browser-alert target suppression with inbox access.');
}

async function checkWorkspaceBrowser(api, page, fixture, browser, owner, trader, pool) {
  const { pageFor, path, present, click } = browser;
  const preferences = '[aria-labelledby=workspace-preferences-heading]';
  const switcher = 'button[aria-label="Switch warehouse"]';
  const primary = 'Yiwu Warehouse';
  const secondary = 'Ningbo Warehouse';
  const patch = (token, json) => api(endpoint, { token, json, method: 'PATCH' });
  const signIn = async (tab, phone) => {
    await tab.locator('[name=identifier]').fill(phone);
    await tab.locator('[name=password]').fill(fixture.password);
    await click(tab, 'Sign in');
  };

  await path(page, '/settings?tab=preferences');
  await present(page, primary, switcher);
  await page.focus(switcher);
  await page.keyboard.press('Enter');
  await click(page, secondary, '[role=menuitemradio]');
  await present(page, secondary, switcher);
  await page.reload({ waitUntil: 'domcontentloaded' });
  await present(page, secondary, switcher);

  await page.click(preferences + ' [aria-label="Default warehouse"]');
  await click(page, secondary, '[role=option]');
  await page.click(preferences + ' [aria-label="Start page"]');
  await click(page, 'Inventory', '[role=option]');
  await page.click(preferences + ' [aria-label="Browser alerts"]');
  await click(page, 'Off on all browsers', '[role=option]');
  await click(page, 'Save preferences', preferences + ' button');
  await present(page, 'Preferences saved.', preferences);
  assert.equal((await api(endpoint, { token: owner.accessToken })).defaultWarehouseId, fixture.unassigned);

  const tab = await pageFor(undefined);
  await path(tab, '/sign-in');
  await signIn(tab, '0001');
  await tab.waitForFunction(() => location.pathname === '/inventory');
  await present(tab, secondary, switcher);
  await path(tab, '/inbox');
  await present(tab, 'Off in preferences');

  await tab.click('button[aria-label="Display language"]');
  await click(tab, 'العربية', '[role=menuitemradio]');
  await tab.waitForFunction(() => document.documentElement.dir === 'rtl');
  assert.equal((await api(endpoint, { token: owner.accessToken })).language, 'ar');
  await tab.click('button[aria-label="قائمة الحساب"]');
  await click(tab, 'تسجيل الخروج', '[role=menuitem]');
  await tab.waitForFunction(() => document.documentElement.lang === 'en');
  await signIn(tab, '0002');
  await tab.waitForSelector('button[aria-label="Account menu"]');
  assert.equal(new URL(tab.url()).pathname, '/inbox');
  assert.equal(await tab.evaluate(() => document.documentElement.lang), 'en');
  const traderPreferences = await api(endpoint, { token: trader.accessToken });
  assert.equal(traderPreferences.language, null);
  assert.equal(traderPreferences.startPage, null);
  assert.equal(traderPreferences.browserAlerts, null);
  await tab.close();

  await patch(owner.accessToken, { language: null });
  const link = await pageFor(undefined);
  await path(link, '/inventory?warehouseId=' + fixture.warehouse + '&tab=movements');
  await signIn(link, '0001');
  await present(link, primary, switcher);
  assert.equal(new URL(link.url()).searchParams.get('tab'), 'movements');
  await link.close();

  const denied = await pageFor(undefined);
  await path(denied, '/inventory?warehouseId=' + fixture.unassigned + '&tab=movements');
  await signIn(denied, '0002');
  await denied.waitForFunction(() => location.pathname === '/inventory');
  assert.equal(new URL(denied.url()).search, '');
  assert.equal(await denied.$(switcher), null);
  await denied.close();

  await pool.query('DELETE FROM memberships WHERE user_id = $1 AND warehouse_id = $2', [owner.user.id, fixture.unassigned]);
  await path(page, '/settings');
  await page.waitForFunction(label => document.querySelector('header')?.textContent.includes(label), {}, primary);
  assert.equal(await page.$(switcher), null);
  await pool.query('INSERT INTO memberships(tenant_id, user_id, warehouse_id) VALUES ($1,$2,$3)',
    [owner.user.tenantId, owner.user.id, fixture.unassigned]);
  await patch(owner.accessToken, { defaultWarehouseId: null, startPage: null, browserAlerts: null });

  for (const locale of ['en', 'ar', 'zh-Hans']) {
    const narrow = await pageFor(owner, locale, true);
    await narrow.setViewport({ width: 320, height: 844 });
    await path(narrow, '/settings?tab=preferences');
    await narrow.waitForSelector(preferences + ' [role=combobox]', { visible: true });
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), locale + ' overflow');
    assert.equal(await narrow.evaluate(() => document.documentElement.dir), locale === 'ar' ? 'rtl' : 'ltr');
    await narrow.close();
  }
  console.log('PASS Chrome workspace default and switcher, preferred landing page, authorized and denied resume, browser alerts, shared-browser language isolation, and narrow EN/AR/ZH.');
}

module.exports = { checkOfficeWorkspace, checkWorkspaceBrowser };
