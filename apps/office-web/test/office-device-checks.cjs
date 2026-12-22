const assert = require('node:assert/strict');
const { randomBytes, randomUUID } = require('node:crypto');

const sessionsPath = '/auth/sessions';
const activityPath = '/auth/activity';
const chromeUA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/123.0.0.0 Safari/537.36';
const safariUA = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Version/17.0 Mobile/15E148 Safari/604.1';
const edgeUA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/123.0.0.0 Safari/537.36 Edg/123.0.0.0';

async function seedActivity(pool, user, count) {
  const { rows } = await pool.query(
    `INSERT INTO audit_events (tenant_id, user_id, entity, entity_id, action, after, created_at)
     SELECT $1, $2, 'user', $2, 'profile.name_updated',
            '{"private":"synthetic audit payload"}'::jsonb, '2025-01-01 00:00:00.123456+00'::timestamptz
     FROM generate_series(1, $3) RETURNING id`, [user.tenantId, user.id, count],
  );
  return rows.map(row => row.id).sort().reverse();
}

function login(api, password, phone, deviceId = randomUUID(), userAgent) {
  return api('/auth/login', {
    json: { phone, password, deviceId }, status: 201,
    headers: userAgent ? { 'user-agent': userAgent } : {},
  });
}

function refresh(api, refreshToken, status = 201, userAgent) {
  return api('/auth/refresh', {
    json: { refreshToken }, status, headers: userAgent ? { 'user-agent': userAgent } : {},
  });
}

async function checkOfficeDevices(api, fixture, pool, staff) {
  const { password } = fixture;
  const [worker, home, otherTenant] = await Promise.all(['0003', '0001', '0004'].map(phone => login(api, password, phone)));

  if (fixture.legacyOfficeSession) {
    const legacy = fixture.legacyOfficeSession;
    const before = await api(sessionsPath, { token: home.accessToken });
    assert.equal(before.find(item => item.id === legacy.id).device, null);
    const upgraded = await refresh(api, legacy.refreshToken, 201, safariUA);
    assert.equal(upgraded.sessionId, legacy.id);
    const after = await api(sessionsPath, { token: home.accessToken });
    assert.deepEqual(after.find(item => item.id === legacy.id).device, { browser: 'safari', platform: 'iphone' });
    assert.equal(after.find(item => item.id === legacy.id).deviceId, legacy.deviceId);
  }

  // Extra synthetic accounts keep the earlier password and receiving regressions independent.
  await pool.query(`INSERT INTO users (tenant_id, name, phone, role, password_hash)
    SELECT tenant_id, 'Synthetic office device', sample.phone, 'owner', password_hash
    FROM users CROSS JOIN (VALUES ('0011'), ('0012')) AS sample(phone)
    WHERE id = $1`, [home.user.id]);

  const currentInstallation = randomUUID(), remoteInstallation = randomUUID();
  const sameBrowser = await login(api, password, '0011', currentInstallation, chromeUA);
  const remote = await login(api, password, '0011', remoteInstallation, edgeUA);
  const current = await login(api, password, '0011', currentInstallation, chromeUA);
  const expired = await login(api, password, '0011');
  const otherAccount = await login(api, password, '0012');
  const token = current.accessToken;

  await pool.query("UPDATE auth_sessions SET expires_at = now() - interval '1 second' WHERE id = $1", [expired.sessionId]);
  const list = await api(sessionsPath, { token });
  assert.equal(list[0].id, current.sessionId);
  assert.equal(list[0].deviceId, currentInstallation);
  assert.deepEqual(list[0].device, { browser: 'chrome', platform: 'linux' });
  assert.deepEqual(list.find(item => item.id === remote.sessionId).device, { browser: 'edge', platform: 'windows' });
  assert.ok(!list.some(item => [expired.sessionId, otherAccount.sessionId, otherTenant.sessionId].includes(item.id)));
  assert.ok(!JSON.stringify(list).includes('Mozilla'));
  await api(activityPath, { status: 401 });
  await api(activityPath, { token: worker.accessToken, status: 403 });
  await api(sessionsPath + '/revoke-others', { method: 'POST', token: worker.accessToken, status: 403 });
  await api(activityPath + '?limit=101', { token, status: 400 });
  await api(activityPath + '?cursor=invalid', { token, status: 400 });

  const tiedEvents = await seedActivity(pool, current.user, 4);
  const privateMarker = (await seedActivity(pool, otherAccount.user, 1))[0];
  const { items: foreignEvents } = await api(activityPath + '?cursor=' + privateMarker, { token });
  assert.deepEqual(foreignEvents, []);

  await api('/staff/push', {
    token: remote.accessToken, method: 'PUT', json: {
      provider: 'web', installationId: remoteInstallation,
      target: { endpoint: 'https://fcm.googleapis.com/fcm/send/' + randomUUID(),
        keys: { p256dh: randomBytes(65).toString('base64url'), auth: randomBytes(16).toString('base64url') } },
    },
  });
  const revoke = () => api(sessionsPath + '/revoke-others', { token, method: 'POST' });
  const revoked = await Promise.all([revoke(), revoke()]);
  assert.deepEqual(revoked.map(item => item.revokedCount).sort(), [0, 2]);
  assert.ok(await staff.isDetached('web', remoteInstallation));
  for (const session of [remote, sameBrowser]) {
    await api(sessionsPath, { token: session.accessToken, status: 401 });
    await refresh(api, session.refreshToken, 401);
  }
  const same = await refresh(api, current.refreshToken);
  assert.equal(same.sessionId, current.sessionId);
  assert.deepEqual((await api(sessionsPath, { token: same.accessToken })).map(item => item.id), [current.sessionId]);
  for (const session of [otherAccount, otherTenant]) {
    await api(sessionsPath, { token: session.accessToken });
  }

  const events = [];
  let nextCursor = null;
  do {
    const page = await api(activityPath + '?limit=2' + (nextCursor ? '&cursor=' + nextCursor : ''), { token });
    assert.equal(page.items.length <= 2, true);
    assert.ok(!page.items.some(event => events.some(previous => previous.id === event.id)));
    events.push(...page.items);
    nextCursor = page.nextCursor;
  } while (nextCursor);
  assert.equal(events.filter(event => event.kind === 'auth.other_sessions_revoked').length, 1);
  assert.ok(!events.some(event => event.kind === 'auth.refresh' || event.id === privateMarker));
  assert.deepEqual(events.filter(event => tiedEvents.includes(event.id)).map(event => event.id), tiedEvents);
  assert.ok(events.some(event => event.kind === 'auth.sign_in' && event.device?.browser === 'edge'));
  assert.ok(events.every(event => Object.keys(event).sort().join(',') === 'device,id,kind,occurredAt'));
  assert.ok(!JSON.stringify(events).includes('synthetic audit payload'));
  const { items } = await api(activityPath, { token: otherAccount.accessToken });
  assert.ok(!items.some(event => event.kind === 'auth.other_sessions_revoked'));
  console.log('PASS account devices, legacy refresh labels, concurrent bulk revocation, push detach, activity pagination and tenant/account isolation.');
}

async function checkDeviceBrowser(api, page, fixture, browser, owner, pool) {
  const { pageFor, path, present, click, capture, requests } = browser;
  const domain = '[aria-labelledby=account-devices-heading]';
  const activity = '[aria-labelledby=account-activity-heading]';
  const nav = 'nav[aria-label="Settings"] a';
  async function assertIdentityLayout(tab, row) {
    const label = await tab.waitForFunction(selector =>
      [...document.querySelectorAll(selector + ' bdi')].find(node => node.textContent.includes('Microsoft Edge')), {}, row);
    assert.ok(await label.evaluate(name => {
      const icon = name.parentElement.previousElementSibling;
      if (!(icon instanceof SVGElement)) return false;
      const iconBounds = icon.getBoundingClientRect();
      const nameBounds = name.getBoundingClientRect();
      const gap = document.documentElement.dir === 'rtl'
        ? iconBounds.left - nameBounds.right : nameBounds.left - iconBounds.right;
      return iconBounds.width === 18 && gap >= 4 &&
        iconBounds.top < nameBounds.bottom && nameBounds.top < iconBounds.bottom;
    }), 'The device icon and name should sit next to each other');
    await label.dispose();
  }

  await login(api, fixture.password, '0001', randomUUID(), edgeUA);
  await seedActivity(pool, owner.user, 25);
  await path(page, '/settings?tab=devices');
  await present(page, 'Microsoft Edge on Windows', domain);
  await present(page, 'Current session', domain);
  await assertIdentityLayout(page, domain + ' tbody tr');
  await capture(page, 'settings-devices-desktop');
  let resumeActivity;
  const pausedActivity = new Promise(resolve => { resumeActivity = resolve; });
  requests.before = { path: '/auth/activity', run: () => pausedActivity };
  try {
    await click(page, 'Activity', nav);
    await page.waitForSelector(activity + ' .record-skeleton', { visible: true });
  } finally {
    resumeActivity();
  }
  await page.waitForSelector(activity + ' tbody tr');
  assert.equal((await page.$$(activity + ' tbody tr')).length, 20);
  await present(page, 'Microsoft Edge on Windows', activity + ' tbody');
  assert.ok(await page.$$eval(activity + ' tbody tr', rows => rows.every(row =>
    row.querySelector('td:first-child svg') && row.querySelector('time[datetime]')) &&
    rows.some(row => row.cells[0].textContent === 'Display name updated' && row.cells[1].textContent === 'Profile')));
  await capture(page, 'settings-activity-desktop');
  await present(page, 'Load older activity', activity + ' button');
  await page.focus(activity + ' button');
  await page.keyboard.press('Enter');
  await page.waitForFunction(selector => document.querySelectorAll(selector + ' tbody tr').length > 20, {}, activity);
  await click(page, 'Devices', nav);
  await click(page, 'Sign out other sessions', domain + ' button');
  await page.waitForSelector('[role=dialog]');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => document.activeElement.textContent.trim() === 'Sign out other sessions');
  await page.keyboard.press('Enter');
  await click(page, 'Sign out other sessions', '[role=dialog] button');
  await present(page, 'Other sessions signed out (', domain);
  await page.waitForFunction(() => document.activeElement.id === 'account-devices-heading');
  assert.equal(new URL(page.url()).searchParams.get('tab'), 'devices');
  await click(page, 'Activity', nav);
  await present(page, 'Other sessions signed out', activity);

  const shared = await pageFor(undefined);
  async function signIn(phone) {
    await shared.locator('[name=identifier]').fill(phone);
    await shared.locator('[name=password]').fill(fixture.password);
    await click(shared, 'Sign in');
    await shared.waitForSelector('button[aria-label="Account menu"]');
  }
  await path(shared, '/sign-in');
  await signIn('0001');
  await path(shared, '/settings?tab=activity');
  await present(shared, 'Other sessions signed out', activity);
  const installation = await shared.evaluate(() => localStorage.getItem('jahez.office.installation'));
  assert.ok(installation);
  await shared.click('button[aria-label="Account menu"]');
  await click(shared, 'Sign out', '[role=menuitem]');
  await shared.waitForSelector('[name=identifier]');
  await signIn('0002');
  await path(shared, '/settings?tab=activity');
  await shared.waitForSelector(activity + ' tbody tr');
  assert.equal(await shared.evaluate(() => localStorage.getItem('jahez.office.installation')), installation);
  assert.ok(!(await shared.$eval(activity, item => item.textContent)).includes('Other sessions signed out'));
  await shared.close();

  await login(api, fixture.password, '0001', randomUUID(), edgeUA);
  for (const locale of ['en', 'ar', 'zh-Hans']) {
    const narrow = await pageFor(owner, locale, true);
    await narrow.setViewport({ width: 320, height: 844 });
    await path(narrow, '/settings?tab=devices');
    await narrow.waitForSelector(domain + ' li');
    await assertIdentityLayout(narrow, domain + ' li');
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), locale);
    await capture(narrow, 'settings-devices-' + locale);
    await path(narrow, '/settings?tab=activity');
    await narrow.waitForSelector(activity + ' li');
    assert.ok(await narrow.$eval(activity + ' li', card => {
      const title = card.querySelector('strong').getBoundingClientRect();
      const detail = card.querySelector('bdi').getBoundingClientRect();
      const icon = card.querySelector('svg').getBoundingClientRect();
      const edge = document.documentElement.dir === 'rtl' ? 'right' : 'left';
      return icon.width === 16 && Math.abs(title[edge] - detail[edge]) < 1 &&
        Boolean(card.querySelector('time[datetime]'));
    }), 'Activity details should align below the event name in ' + locale);
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), locale);
    assert.equal(await narrow.evaluate(() => document.documentElement.dir), locale === 'ar' ? 'rtl' : 'ltr');
    await capture(narrow, 'settings-activity-' + locale);
    await narrow.close();
  }
  console.log('PASS Chrome device labels, other-session confirmation and focus, activity pagination, shared-browser account isolation and 320 px EN/AR/ZH.');
}

module.exports = { checkOfficeDevices, checkDeviceBrowser };
