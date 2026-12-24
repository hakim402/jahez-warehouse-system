const assert = require('node:assert/strict');

async function checkSignInProtection(upstream, fixture, pool) {
  const origin = new URL(upstream).origin;
  const office = { origin, 'x-jahez-office': '1' };
  const legacy = {};
  const password = fixture.password;
  async function post(path, json, headers = office) {
    const response = await fetch(origin + '/api/v1/auth' + path, {
      method: 'POST', headers: { 'content-type': 'application/json', ...headers },
      body: JSON.stringify(json), signal: AbortSignal.timeout(12_000),
    });
    return {
      status: response.status,
      body: response.status === 204 ? null : await response.json(),
      cookie: response.headers.get('set-cookie'), retry: response.headers.get('retry-after'),
    };
  }
  const check = (result, status) => {
    assert.equal(result.status, status, JSON.stringify({ code: result.body?.code, message: result.body?.message }));
    return result;
  };
  const cookiePair = value => value.split(';')[0];
  const cookieHeaders = value => ({ ...office, cookie: cookiePair(value) });
  const officeLogin = identity => post('/office/login', { ...identity, password });
  const officeRefresh = (session, cookie, headers = office) => post('/office/session/refresh', { sessionId: session.sessionId },
    { ...headers, cookie: cookiePair(cookie) });
  const traderEmail = 'office-security-trader@example.test';
  const workerEmail = 'worker-security@example.test';
  await pool.query("UPDATE users SET sign_in_email = $1 WHERE phone = '0002'", [traderEmail]);
  await pool.query("UPDATE users SET sign_in_email = $1 WHERE phone = '0003'", [workerEmail]);

  const deniedOrigin = await post('/office/login', { phone: '0002', password }, { ...office, origin: 'https://unrelated.example.test' });
  check(deniedOrigin, 403);
  check(await post('/office/login', { phone: '0002', password }, { origin }), 403);
  check(await post('/office/login', { phone: '0003', password }), 401);

  const workers = [
    check(await post('/login', { phone: '0003', password }, legacy), 201).body,
    check(await post('/login/worker-email', { email: workerEmail, password }, legacy), 201).body,
  ];
  for (const session of workers) {
    assert.equal(session.user.role, 'worker');
    assert.equal(check(await post('/refresh', { refreshToken: session.refreshToken }, legacy), 201).body.sessionId, session.sessionId);
  }
  if (fixture.legacyOfficeSession) {
    const previous = fixture.legacyOfficeSession;
    assert.equal(check(await post('/refresh', { refreshToken: previous.refreshToken }, legacy), 201).body.sessionId, previous.id);
  }

  const phone = check(await officeLogin({ phone: '0002' }), 201);
  const email = check(await officeLogin({ email: traderEmail.toUpperCase() }), 201);
  assert.equal(phone.body.user.id, email.body.user.id);
  assert.ok(!('refreshToken' in phone.body) && !('refreshToken' in email.body));
  assert.match(email.cookie, /^__Host-jahez-office-refresh=[0-9a-f]{64}; Path=\/; HttpOnly; Secure; SameSite=Strict$/i);
  const raw = cookiePair(email.cookie).split('=')[1];
  check(await post('/refresh', { refreshToken: raw }, legacy), 401);
  check(await officeRefresh(phone.body, email.cookie), 401);
  check(await officeRefresh(email.body, email.cookie, { ...office, origin: 'https://unrelated.example.test' }), 403);
  check(await post('/office/session/logout', { sessionId: phone.body.sessionId }, cookieHeaders(email.cookie)), 401);

  const refreshed = check(await officeRefresh(email.body, email.cookie), 201);
  assert.ok(!('refreshToken' in refreshed.body));
  assert.equal(refreshed.body.sessionId, email.body.sessionId);
  assert.notEqual(refreshed.cookie, email.cookie);
  check(await officeRefresh(email.body, email.cookie), 401);
  const loggedOut = check(await post('/office/session/logout', { sessionId: email.body.sessionId }, cookieHeaders(refreshed.cookie)), 204);
  assert.match(loggedOut.cookie, /^__Host-jahez-office-refresh=;.*Secure.*SameSite=Strict/i);
  check(await officeRefresh(email.body, refreshed.cookie), 401);
  const expired = await pool.query("UPDATE auth_sessions SET last_used_at = now() - interval '31 minutes' WHERE id=$1", [phone.body.sessionId]);
  assert.equal(expired.rowCount, 1);
  check(await officeRefresh(phone.body, phone.cookie), 401);

  await pool.query('DELETE FROM sign_in_budgets');
  const unknown = check(await post('/office/login', { email: 'absent@example.test', password }), 401);
  const failures = await Promise.all(Array.from({ length: 10 }, (_, index) => post(index % 2 ? '/login' : '/office/login', {
    ...(index % 2 ? { phone: '0002' } : { email: traderEmail.toUpperCase() }), password: 'synthetic-wrong-password',
  })));
  assert.equal(failures.filter(item => item.status === 401).length, 8);
  for (const failure of failures) {
    if (failure.status === 401) assert.deepEqual(failure.body, unknown.body);
    else {
      check(failure, 429);
      assert.equal(failure.body.code, 'SIGN_IN_RATE_LIMITED');
      assert.equal(Number(failure.retry), failure.body.retryAfter);
    }
  }
  check(await officeLogin({ phone: '0002' }), 429);
  check(await officeLogin({ phone: '0006' }), 201);
  await pool.query("UPDATE sign_in_budgets SET expires_at = now() - interval '1 second'");
  check(await officeLogin({ email: traderEmail }), 201);
  check(await post('/office/login', { phone: '0002', password: 'x'.repeat(129) }), 401);

  await pool.query('DELETE FROM sign_in_budgets');
  check(await post('/office/login', { phone: '0002' }), 401);
  assert.equal((await pool.query('UPDATE sign_in_budgets SET attempts = 179')).rowCount, 1);
  check(await post('/office/login', {}, { ...office, 'x-forwarded-for': '192.0.2.2' }), 401);
  check(await post('/office/login', {}, { ...office, 'x-forwarded-for': '192.0.2.4' }), 429);
  await pool.query('DELETE FROM sign_in_budgets');
  console.log('PASS sign-in protection: shared alias and network budgets, concurrent attempts, cooldown, generic failures, old phone/email and refresh, Office CSRF and role checks, cookie rotation, logout and idle expiry.');
}

async function checkSignInBrowser(fixture, { trader }, browser, pool) {
  const { pageFor, path, present, click, capture } = browser;
  const email = 'trader-login-browser@example.test';
  await pool.query('UPDATE users SET sign_in_email = $1 WHERE id = $2', [email, trader.user.id]);
  const page = await pageFor(undefined);
  await path(page, '/sign-in');
  await present(page, 'Warehouse operations', 'aside');
  await capture(page, 'split-sign-in-desktop');
  for (const [locale, direction, heading] of [['en', 'ltr', 'Sign in'], ['ar', 'rtl', 'تسجيل الدخول'], ['zh-Hans', 'ltr', '登录']]) {
    const narrow = await pageFor(undefined, locale, true);
    await narrow.setViewport({ width: 320, height: 844 });
    await path(narrow, '/sign-in');
    await present(narrow, heading, 'h1');
    assert.deepEqual(await narrow.evaluate(() => [document.documentElement.dir,
      document.documentElement.scrollWidth <= innerWidth, document.querySelector('main aside').getClientRects().length]),
    [direction, true, 0]);
    await capture(narrow, 'split-sign-in-' + locale);
    await narrow.close();
  }

  for (let attempt = 0; attempt < 9; attempt += 1) {
    await page.locator('[name=identifier]').fill(email);
    await page.locator('[name=password]').fill('synthetic-incorrect-password');
    const response = page.waitForResponse(item => item.url().endsWith('/auth/office/login'));
    await click(page, 'Sign in');
    assert.equal((await response).status(), attempt < 8 ? 401 : 429);
  }
  await present(page, 'Too many sign-in attempts.');
  assert.equal(await page.$eval('button[type=submit]', button => button.disabled), true);
  await capture(page, 'split-sign-in-cooldown');

  await pool.query("UPDATE sign_in_budgets SET expires_at = now() - interval '1 second'");
  await path(page, '/sign-in');
  await page.locator('[name=identifier]').fill(email);
  await page.locator('[name=password]').fill(fixture.password);
  await click(page, 'Sign in');
  await page.waitForSelector('header button[data-profile-menu]');
  const cookie = (await page.browserContext().cookies()).find(item => item.name === '__Host-jahez-office-refresh');
  assert.ok(cookie?.secure && cookie.httpOnly);
  const logout = page.waitForResponse(response => response.url().endsWith('/auth/office/session/logout'));
  await page.click('button[aria-label="Sign out"]');
  assert.equal((await logout).status(), 204);
  await present(page, 'Sign in', 'h1');
  assert.equal((await page.browserContext().cookies()).some(item => item.name === cookie.name), false);
  await page.close();
  console.log('PASS Chrome split sign-in: desktop, 320 px EN/AR/ZH, generic failures, temporary cooldown, email sign-in and cookie logout.');
}

module.exports = { checkSignInProtection, checkSignInBrowser };
