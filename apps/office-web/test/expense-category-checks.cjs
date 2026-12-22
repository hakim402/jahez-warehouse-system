const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

const categories = '/expense-categories';
const expenseBody = (warehouseId, categoryId) => ({
  warehouseId, categoryId, clientOperationId: randomUUID(),
  amount: '13.2', currency: 'CNY', expenseDate: '2026-12-05', noInvoiceNote: 'Synthetic expense',
});

async function checkCategoryTrash(api, fixture, pool) {
  const login = async phone => (await api('/auth/login', { status: 201, json: { phone, password: fixture.password } })).accessToken;
  const [owner, trader, worker, other, secondTrader] = await Promise.all(['0001', '0002', '0003', '0004', '0006'].map(login));
  const create = (name, nameCn) => api(categories, { token: owner, status: 201, json: { name, nameCn } });
  const remove = (item, status, token = owner) => api(categories + '/' + item.id, { token, method: 'DELETE', status });
  const trash = async item => (await api('/trash', { token: owner })).items.find(entry => entry.kind === 'expense_category' && entry.name === item.name);
  const restore = (item, token, status = 201) => api('/trash/' + item.id + '/restore', { token, method: 'POST', status });
  const item = await create('Synthetic category Trash check', '测试费用');
  await remove(item, 403, trader);
  await remove(item, 403, worker);
  await remove(item, 404, other);
  await remove(item, 204);
  assert.ok(!(await api(categories, { token: trader })).categories.some(category => category.id === item.id));
  const entry = await trash(item);
  assert.ok(entry);
  assert.equal(Date.parse(entry.expiresAt) - Date.parse(entry.deletedAt), 30 * 86400000);
  await restore(entry, other, 404);
  const duplicate = await create(item.name);
  await restore(entry, owner, 409);
  assert.equal((await trash(item)).id, entry.id);
  await api(categories + '/' + duplicate.id, { token: owner, method: 'PATCH', json: { name: item.name + ' renamed' } });
  await restore(entry, owner);
  assert.deepEqual((await api(categories, { token: trader })).categories.find(category => category.id === item.id), item);

  const otherWarehouse = await api('/expenses', {
    token: secondTrader, json: expenseBody(fixture.unassigned, item.id), status: 201,
  });
  await api('/expenses/' + otherWarehouse.id, { token: owner, status: 404 });
  await remove(item, 409);
  assert.equal(await trash(item), undefined);
  await api(categories + '/' + item.id, { token: owner, method: 'PATCH', json: { active: false } });
  await api('/expenses', { token: trader, json: expenseBody(fixture.warehouse, item.id), status: 409 });
  assert.equal((await api('/expenses/' + otherWarehouse.id, { token: secondTrader })).categoryId, item.id);

  const unused = await create('Synthetic expired category');
  await remove(unused, 204);
  const expired = await trash(unused);
  await pool.query("UPDATE system_trash SET expires_at = now() - interval '1 second' WHERE id = $1", [expired.id]);
  await restore(expired, owner, 404);
  await pool.query('SELECT purge_expired_trash()');
  assert.equal((await pool.query('SELECT id FROM system_trash WHERE id = $1', [expired.id])).rowCount, 0);
  assert.equal((await pool.query("SELECT id FROM audit_events WHERE entity_id = $1 AND action = 'expense_category.create' AND after IS NULL", [unused.id])).rowCount, 1);

  const racing = await create('Synthetic category race');
  const outcomes = await Promise.all([
    api(categories + '/' + racing.id, { token: owner, method: 'DELETE', status: [204, 409] }),
    api('/expenses', { token: trader, json: expenseBody(fixture.warehouse, racing.id), status: [201, 404] }),
  ]);
  const moved = Boolean(await trash(racing));
  assert.equal(outcomes[0] === undefined, moved);
  assert.equal(Boolean(outcomes[1].id), !moved);
  console.log('PASS expense category owner and tenant scope, external-warehouse reference protection, restore conflict, expiry and concurrent expense creation.');
}

async function checkSettingsBrowser(api, fixture, { owner, trader }, browser, delivery, pool) {
  const { page, pageFor, path, present, click, capture } = browser;
  const dialog = '[role="dialog"]';
  const nav = 'nav[aria-label="Settings"]';
  await path(page, '/');
  const accountMenu = 'button[aria-label="Account menu"]';
  await page.waitForSelector(accountMenu);
  await page.focus(accountMenu);
  await page.keyboard.press('Enter');
  await click(page, 'My account', '[role="menuitem"]');
  await present(page, 'My account');
  await page.locator('input[placeholder="Display name"]').fill('Profile browser owner');
  await click(page, 'Save', 'main button');
  await present(page, 'Profile saved.');
  await page.click(accountMenu);
  await present(page, 'Profile browser owner', '[role="menu"]');
  await page.keyboard.press('Escape');
  const email = 'browser-owner@example.test';
  await page.locator('input[placeholder="New sign-in email"]').fill(email);
  await page.locator('input[placeholder="Current password"]').fill(fixture.password);
  await click(page, 'Send verification code', 'main button');
  await page.waitForSelector('input[placeholder="Verification code"]');
  await page.locator('input[placeholder="Verification code"]').fill(delivery.code(email));
  await click(page, 'Verify email', 'main button');
  await present(page, 'Verified email');
  const newTab = await pageFor(undefined);
  await path(newTab, '/sign-in');
  await newTab.locator('[name="identifier"]').fill(email);
  await newTab.locator('[name="password"]').fill(fixture.password);
  await click(newTab, 'Sign in');
  await newTab.waitForSelector(accountMenu);
  await newTab.close();
  await present(page, 'Active sessions');
  await page.waitForSelector('button[id^="session-actions-"]');
  await page.click('button[id^="session-actions-"]');
  await click(page, 'Sign out', '[role="menuitem"]');
  await present(page, 'Sign out of this device?', dialog);
  await page.keyboard.press('Escape');
  await page.waitForSelector(dialog, { hidden: true });
  await click(page, 'Users & access', nav + ' a');
  await page.waitForSelector('button[id^="user-actions-"]');
  await page.click('button[id^="user-actions-"]');
  await click(page, 'Edit user', '[role="menuitem"]');
  await page.waitForSelector(dialog + ' input');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => document.activeElement.id.startsWith('user-actions-'));
  await capture(page, 'settings-users');
  await path(page, '/settings?tab=receiving-notifications');
  await present(page, 'Receiving tolerances');
  await present(page, 'Receiving notifications');
  await capture(page, 'settings-receiving');
  await path(page, '/expenses');
  await click(page, 'Categories', 'main a');
  await present(page, 'Expense categories');
  await click(page, 'Add category');
  await page.type(dialog + ' input[placeholder="Name"]', 'Browser test category');
  await click(page, 'Save', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  await present(page, 'Browser test category');
  const action = (name) => 'button[aria-label="Actions for ' + name + '"]';
  await page.click(action('Browser test category'));
  await click(page, 'Edit', '[role="menuitem"]');
  await page.locator(dialog + ' input[placeholder="Name"]').fill('Browser edited category');
  await click(page, 'Save', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  await page.click(action('Browser edited category'));
  await click(page, 'Move to Trash', '[role="menuitem"]');
  await click(page, 'Move to Trash', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  await page.waitForSelector(action('Browser edited category'), { hidden: true });
  await path(page, '/trash');
  await present(page, 'Browser edited category');
  await click(page, 'Restore', 'main button');
  await page.waitForFunction(() => !document.querySelector('main tbody')?.textContent.includes('Browser edited category'));
  await path(page, '/settings?tab=categories');
  await page.waitForSelector(action('Browser edited category'));
  await capture(page, 'expense-categories');

  const token = owner.accessToken;
  const used = await api(categories, { token, status: 201, json: { name: 'Browser used category' } });
  await api('/expenses', { token, status: 201, json: expenseBody(fixture.warehouse, used.id) });
  await page.reload();
  await page.waitForSelector(action(used.name));
  await page.click(action(used.name));
  await click(page, 'Move to Trash', '[role="menuitem"]');
  await click(page, 'Move to Trash', dialog + ' button');
  await present(page, 'used by existing expenses', dialog);
  await click(page, 'Deactivate', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  assert.equal((await api(categories, { token })).categories.find(category => category.id === used.id).active, false);
  for (const language of ['en', 'ar', 'zh-Hans']) {
    const narrow = await pageFor(owner, language, true);
    await narrow.setViewport({ width: 320, height: 844 });
    for (const [route, control] of [
      ['/settings', 'button[id^="session-actions-"]'],
      ['/settings?tab=users', 'button[id^="user-actions-"]'],
      ['/settings?tab=receiving', 'main form select'],
      ['/expenses/categories', 'button[id^="expense-category-"]:not(#expense-category-add)'],
    ]) {
      await path(narrow, route);
      await narrow.waitForSelector(control, { visible: true });
      assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), route + ' ' + language);
    }
    await narrow.close();
  }
  const other = await pageFor(trader);
  await path(other, '/expenses/categories');
  await other.waitForFunction(() => location.pathname === '/expenses');
  assert.equal(await other.$('a[href="/expenses/categories"]'), null);
  await path(other, '/settings?tab=users');
  await present(other, 'Active sessions');
  assert.equal(await other.$(nav), null);
  await require('./office-device-checks.cjs').checkDeviceBrowser(api, page, fixture, browser, owner, pool);
  await require('./office-workspace-checks.cjs').checkWorkspaceBrowser(api, page, fixture, browser, owner, trader, pool);
  await require('./staff-invitation-checks.cjs').checkInvitationBrowser(page, browser, owner, trader, delivery);
  await require('./office-password-checks.cjs').checkPasswordBrowser(page, fixture, browser, delivery, email, owner);
  console.log('PASS profile shortcut, display name, simulated verification and email sign-in, Settings links and session actions, user menu focus, expense category create/edit/Trash/restore, in-use deactivation, trader denial and narrow EN/AR/ZH.');
}

module.exports = { checkCategoryTrash, checkSettingsBrowser };
