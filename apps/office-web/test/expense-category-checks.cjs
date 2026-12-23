const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { readFile } = require('node:fs/promises');
const { join } = require('node:path');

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
  const avatar = 'main button[aria-label="Change photo"]';
  const securityPanel = 'main section[aria-labelledby="sign-in-security-heading"]';
  const token = owner.accessToken;
  const photo = new FormData();
  const logo = await readFile(join(__dirname, '../../server/dist/assets/receipt-documents/voucher-logo.png'));
  photo.set('photo', new Blob([logo], { type: 'image/png' }), 'synthetic-avatar.png');
  await api('/auth/profile/photo', { token, method: 'PUT', form: photo, status: 204 });
  await api('/auth/profile/photo', { token: trader.accessToken, method: 'PUT', form: photo, status: 204 });

  await path(page, '/');
  const profileTrigger = 'header button[data-profile-menu]';
  await page.waitForSelector(profileTrigger + ' img', { visible: true });
  await page.focus(profileTrigger);
  await page.keyboard.press('Enter');
  await page.waitForSelector('[role="menuitem"][href="/settings"]');
  await page.keyboard.press('Home');
  await page.keyboard.press('Enter');
  await present(page, 'Profile details');
  await page.waitForSelector(avatar + ' img', { visible: true });
  assert.equal(await page.$eval('input[placeholder="Sign-in phone"]', input => input.readOnly), true);
  assert.ok(await page.evaluate((selector, securitySelector, tabsSelector) => {
    const bounds = element => element.getBoundingClientRect();
    const button = bounds(document.querySelector(selector));
    const profile = bounds(document.querySelector('main section[aria-label="Profile details"]'));
    const security = bounds(document.querySelector(securitySelector));
    const tabs = bounds(document.querySelector(tabsSelector));
    const name = bounds(document.querySelector('input[placeholder="Display name"]'));
    const phone = bounds(document.querySelector('input[placeholder="Sign-in phone"]'));
    return profile.width < tabs.width && Math.abs(profile.left - security.left) < 1 &&
      Math.abs(profile.right - security.right) < 1 &&
      Math.abs(profile.left - tabs.left - (tabs.right - profile.right)) < 1 &&
      Math.abs(button.left + button.width / 2 - (profile.left + profile.width / 2)) < 2 &&
      Math.abs(name.width - phone.width) < 2 && name.top === phone.top;
  }, avatar, securityPanel, nav));
  await page.focus(avatar);
  await page.keyboard.press('Enter');
  await present(page, 'Choose photo', dialog);
  const [chooser] = await Promise.all([page.waitForFileChooser(), click(page, 'Choose photo', dialog + ' button')]);
  await chooser.cancel();
  await page.keyboard.press('Escape');
  await page.waitForFunction(selector => document.activeElement.matches(selector), {}, avatar);
  await page.keyboard.press('Enter');
  await click(page, 'Remove photo', dialog + ' button');
  await page.waitForSelector(avatar + ' img', { hidden: true });
  await page.waitForSelector(dialog, { hidden: true });
  await page.waitForFunction(selector => document.activeElement.matches(selector), {}, avatar);
  await page.locator('input[placeholder="Display name"]').fill('Profile browser owner');
  await click(page, 'Save profile', 'main button');
  await present(page, 'Profile saved.');
  await page.waitForSelector(profileTrigger + '[title="Profile browser owner"]');
  assert.equal(await page.$eval(profileTrigger, button => button.textContent), 'PB');
  const email = 'browser-owner@example.test';
  const currentOwner = await api('/users/' + owner.user.id, { token });
  await api('/users/' + owner.user.id, { token, method: 'PATCH',
    json: { expectedVersion: currentOwner.version, signInEmail: email } });
  await page.reload({ waitUntil: 'domcontentloaded' });
  assert.equal(await page.$('main button[aria-label="Sign-in email"]'), null);
  await present(page, email, 'main section[aria-label="Profile details"]');
  await capture(page, 'settings-profile-tabs');
  const newTab = await pageFor(undefined);
  await path(newTab, '/sign-in');
  await newTab.locator('[name="identifier"]').fill(email);
  await newTab.locator('[name="password"]').fill(fixture.password);
  await click(newTab, 'Sign in');
  await newTab.waitForSelector(profileTrigger);
  await newTab.close();
  await click(page, 'Devices', nav + ' a');
  await present(page, 'Active sessions');
  await page.waitForSelector('button[id^="session-actions-"]');
  await page.click('button[id^="session-actions-"]');
  await click(page, 'Sign out', '[role="menuitem"]');
  await present(page, 'Sign out of this device?', dialog);
  await page.keyboard.press('Escape');
  await page.waitForSelector(dialog, { hidden: true });
  await click(page, 'Users & access', nav + ' a');
  const users = '[aria-labelledby="users-access-heading"]';
  const managedPhoto = '#user-actions-' + trader.user.id;
  await page.waitForFunction(selector => {
    const photo = document.querySelector(selector)?.closest('tr')?.querySelector('img');
    return photo?.complete && photo.naturalWidth > 0 && photo.src.startsWith('blob:');
  }, {}, managedPhoto);
  await page.waitForSelector('#user-actions-' + owner.user.id);
  assert.equal(await page.$eval('#user-actions-' + owner.user.id, button => button.closest('tr').querySelector('img')), null);
  await page.waitForSelector('button[id^="user-actions-"]');
  await page.click('button[id^="user-actions-"]');
  await click(page, 'Edit user', '[role="menuitem"]');
  await page.waitForSelector(dialog + ' input');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => document.activeElement.id.startsWith('user-actions-'));
  await capture(page, 'settings-users');

  const testName = 'Synthetic access dialog user';
  await page.click(users + ' [data-user-action=create]');
  await page.waitForSelector(dialog + ' input[placeholder="Name"]');
  await capture(page, 'settings-add-user');
  await click(page, 'Create user', dialog + ' button');
  await page.waitForSelector(dialog + ' input[placeholder="Name"][aria-invalid=true]');
  await page.locator(dialog + ' input[placeholder="Name"]').fill(testName);
  await page.locator(dialog + ' input[name=signInEmail]').fill('pending-worker@example.test');
  await page.locator(dialog + ' input[type=password]').fill(fixture.password);
  await page.click(dialog + ' button[aria-label="Show password"]');
  await page.waitForSelector(dialog + ' button[aria-label="Hide password"]');
  assert.equal(await page.$eval(dialog + ' [autocomplete=new-password]', input => input.type), 'text');
  await page.click(dialog + ' button[aria-label="Hide password"]');
  await page.click(dialog + ' input[type=checkbox]');
  await click(page, 'Create user', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  const created = (await api('/users?search=' + encodeURIComponent(testName), { token })).users[0];
  assert.equal(created.name, testName);
  assert.equal(created.role, 'worker');
  assert.equal(created.phone, null);
  assert.equal(created.signInEmail, 'pending-worker@example.test');
  await page.locator(users + ' input[type=search]').fill('pending-worker@example.test');
  const menu = '#user-actions-' + created.id;
  const openUserAction = async label => {
    await page.waitForSelector(menu);
    await page.click(menu);
    await click(page, label, '[role=menuitem]');
    await page.waitForSelector(dialog);
  };
  await openUserAction('Edit user');
  await page.click(dialog + ' [role=combobox]');
  await click(page, 'Trader', '[role=option]');
  const suggestedEmail = dialog + ' input[name=signInEmail]';
  await page.locator(suggestedEmail).fill('invalid-email');
  await click(page, 'Save changes', dialog + ' button');
  await page.waitForSelector(suggestedEmail + '[aria-invalid=true]');
  await page.locator(suggestedEmail).fill('pending-office-email@example.test');
  await click(page, 'Save changes', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  await page.locator(users + ' input[type=search]').fill('pending-office-email@example.test');
  const readUser = () => api('/users/' + created.id, { token });
  assert.equal((await readUser()).role, 'trader');
  assert.equal((await readUser()).signInEmail, 'pending-office-email@example.test');
  await openUserAction('Reset password');
  await capture(page, 'settings-reset-user');
  const resetPassword = 'Synthetic reset password 42!';
  await page.locator(dialog + ' input[placeholder="New password"]').fill(resetPassword);
  await page.locator(dialog + ' input[placeholder="Repeat new password"]').fill('different password');
  await click(page, 'Reset password', dialog + ' button');
  await present(page, 'Passwords do not match.', dialog);
  await page.locator(dialog + ' input[placeholder="Repeat new password"]').fill(resetPassword);
  await click(page, 'Reset password', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  await api('/auth/login', { status: 201, json: { email: 'pending-office-email@example.test', password: resetPassword } });
  await openUserAction('Disable account');
  assert.ok(await page.$(dialog + ' button.button-danger'));
  await click(page, 'Disable account', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  assert.equal((await readUser()).active, false);
  await openUserAction('Reactivate account');
  await click(page, 'Reactivate account', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  assert.equal((await readUser()).active, true);
  await path(page, '/settings?tab=receiving-notifications');
  await present(page, 'Receiving tolerances');
  await present(page, 'Receiving notifications');
  await capture(page, 'settings-receiving');
  const toleranceForm = 'form[data-tolerance-form]';
  const volume = toleranceForm + ' input[inputmode=decimal]';
  const initialVolume = await page.$eval(volume, input => input.value);
  await page.locator(volume).fill('101');
  await click(page, 'Save', toleranceForm + ' button');
  await page.waitForFunction(selector => document.activeElement.matches(selector + '[aria-invalid=true]'), {}, volume);
  await click(page, 'Discard changes', toleranceForm + ' button');
  assert.equal(await page.$eval(volume, input => input.value), initialVolume);
  const nextVolume = Number(initialVolume) === 5.25 ? 6.25 : 5.25;
  await page.locator(volume).fill(String(nextVolume));
  await click(page, 'Save', toleranceForm + ' button');
  await present(page, 'Receiving tolerances saved.', toleranceForm);
  const savedTolerance = await api('/settings/receiving-tolerances', { token });
  assert.equal(Number(savedTolerance.cbmTolerancePercent), nextVolume);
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
  await page.click(action('Browser edited category'));
  await click(page, 'Restore', '[role=menuitem]');
  await page.waitForFunction(() => !document.querySelector('main tbody')?.textContent.includes('Browser edited category'));
  await path(page, '/settings?tab=categories');
  await page.waitForSelector(action('Browser edited category'));
  await capture(page, 'expense-categories');

  const purge = await api(categories, { token, status: 201, json: { name: 'Permanent deletion fixture' } });
  await api(categories + '/' + purge.id, { token, method: 'DELETE', status: 204 });
  await path(page, '/trash');
  await page.waitForSelector(action(purge.name));
  await page.locator('input[aria-label="Search Trash"]').fill('no matching fixture');
  await present(page, 'No matching records.');
  await page.locator('input[aria-label="Search Trash"]').fill('permanent deletion');
  await page.waitForSelector(action(purge.name));
  await page.click(action(purge.name));
  await click(page, 'Delete permanently', '[role=menuitem]');
  await present(page, purge.name, dialog);
  await page.keyboard.press('Escape');
  await page.waitForFunction(selector => document.activeElement.matches(selector), {}, action(purge.name));
  const phone = await pageFor(owner, 'en', true);
  await phone.setViewport({ width: 320, height: 660 });
  await path(phone, '/trash');
  await phone.waitForSelector('li ' + action(purge.name));
  assert.ok(await phone.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
  await phone.click(action(purge.name));
  await click(phone, 'Delete permanently', '[role=menuitem]');
  await click(phone, 'Delete permanently', dialog + ' button');
  await present(phone, 'Item permanently deleted.');
  await phone.waitForSelector(action(purge.name), { hidden: true });
  await phone.close();
  console.log('PASS Trash desktop and mobile cards, global search, Restore, confirm, keyboard cancellation and permanent deletion.');

  const used = await api(categories, { token, status: 201, json: { name: 'Browser used category' } });
  await api('/expenses', { token, status: 201, json: expenseBody(fixture.warehouse, used.id) });
  await path(page, '/expenses/categories');
  await page.waitForSelector(action(used.name));
  await page.click(action(used.name));
  await click(page, 'Move to Trash', '[role="menuitem"]');
  await click(page, 'Move to Trash', dialog + ' button');
  await present(page, 'used by existing expenses', dialog);
  await click(page, 'Deactivate', dialog + ' button');
  await page.waitForSelector(dialog, { hidden: true });
  assert.equal((await api(categories, { token })).categories.find(category => category.id === used.id).active, false);
  for (const [language, emailLabel] of [['en', 'Sign-in email'], ['ar', 'البريد الإلكتروني لتسجيل الدخول'], ['zh-Hans', '登录邮箱']]) {
    const narrow = await pageFor(owner, language, true);
    await narrow.setViewport({ width: 320, height: 844 });
    for (const [route, control] of [
      ['/settings?tab=account', 'main button[aria-haspopup=dialog]'],
      ['/settings?tab=devices', 'button[id^="session-actions-"]'],
      ['/settings?tab=users', 'button[id^="user-actions-"]'],
      ['/settings?tab=receiving', '[aria-labelledby="receiving-notifications-heading"] form [role=combobox]'],
      ['/expenses/categories', 'button[id^="expense-category-"]:not(#expense-category-add)'],
    ]) {
      await path(narrow, route);
      await narrow.waitForSelector(control, { visible: true });
      assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), route + ' ' + language);
      if (route === '/settings?tab=users') {
        await narrow.waitForFunction(selector => {
          const photo = document.querySelector(selector)?.closest('li')?.querySelector('img');
          return photo?.complete && photo.naturalWidth > 0;
        }, {}, managedPhoto);
        await narrow.click(users + ' [data-user-action=create]');
        await narrow.waitForSelector(dialog + ' [role=combobox]');
        assert.equal(await narrow.$eval(dialog + ' input[name=signInEmail]', input => input.getAttribute('placeholder')), emailLabel);
        assert.ok(await narrow.$eval(dialog, panel => panel.scrollWidth <= panel.clientWidth), language + ' user dialog overflow');
        await capture(narrow, 'settings-add-user-' + language);
        await narrow.keyboard.press('Escape');
      }
    }
    await path(narrow, '/settings');
    await narrow.waitForSelector('main section[aria-label] img, main button[aria-haspopup=dialog]');
    assert.ok(await narrow.$eval(securityPanel, panel => {
      const tabs = document.querySelector('main nav a[aria-current=page]').closest('nav');
      const width = element => element.getBoundingClientRect().width;
      return Math.abs(width(panel) - width(tabs)) < 1 && Math.abs(width(panel.previousElementSibling) - width(tabs)) < 1;
    }), 'Profile cards should use the full available width in ' + language);
    await capture(narrow, 'settings-profile-' + language);
    assert.equal(await narrow.$('main button[aria-label="' + emailLabel + '"]'), null);
    await narrow.close();
  }
  const other = await pageFor(trader);
  await path(other, '/expenses/categories');
  await other.waitForFunction(() => location.pathname === '/expenses');
  assert.equal(await other.$('a[href="/expenses/categories"]'), null);
  await path(other, '/settings?tab=users');
  await present(other, 'Profile details');
  assert.equal(await other.$(nav + ' a[href="/settings?tab=users"]'), null);
  assert.equal(await other.$(nav + ' a[href="/settings?tab=receiving"]'), null);
  await click(other, 'Devices', nav + ' a');
  await present(other, 'Active sessions');
  await require('./office-device-checks.cjs').checkDeviceBrowser(api, page, fixture, browser, owner, pool);
  await require('./office-workspace-checks.cjs').checkWorkspaceBrowser(api, page, fixture, browser, owner, trader, pool);
  await require('./staff-invitation-checks.cjs').checkInvitationBrowser(page, browser, owner, trader, delivery);
  await pool.query('UPDATE users SET verified_sign_in_email = $1 WHERE id = $2', [email, owner.user.id]);
  await require('./office-password-checks.cjs').checkPasswordBrowser(page, fixture, browser, delivery, email, owner);
  console.log('PASS Profile Tabs, avatar dialog and removal, name save, read-only phone, owner-managed email-only creation and sign-in, owner and trader links, expense category lifecycle, and narrow EN/AR/ZH.');
}

module.exports = { checkCategoryTrash, checkSettingsBrowser };
