const assert = require('node:assert/strict');
const { randomBytes, randomUUID, createHash } = require('node:crypto');
const { createRequire } = require('node:module');
const { join } = require('node:path');
const server = createRequire(join(__dirname, '../../server/package.json'));
const { generate } = server('otplib');

const mfa = '/auth/mfa';
const now = () => Math.floor(Date.now() / 1000);
const authenticatorCode = (secret, age = 0) => generate({ secret, epoch: now() - age });
const hasSession = result => Boolean(result.accessToken && result.refreshToken && result.sessionId);
const eventKind = kind => row => row.kind === kind;

async function checkOwnerMfa(api, fixture, pool) {
  const login = (identity = { phone: '0001' }, password = fixture.password, status = 201, deviceId = randomUUID()) =>
    api('/auth/login', { json: { ...identity, password, deviceId }, status });
  const post = (path, token, json, status = 201) => api(path, { token, json, status });
  const statusOf = (token, status = 200) => api(mfa, { token, status });
  const complete = (challenge, code, status = 201) =>
    post('/auth/login/mfa', undefined, { challengeToken: challenge.challengeToken, code }, status);
  const getSession = token => api('/auth/sessions', { token });
  const revoked = async session => {
    await api('/auth/sessions', { token: session.accessToken, status: 401 });
    await post('/auth/refresh', undefined, { refreshToken: session.refreshToken }, 401);
  };

  const [owner, oldSession, trader, worker, foreign] = await Promise.all([
    login(), login(), login({ phone: '0006' }), login({ phone: '0003' }), login({ phone: '0004' }),
  ]);
  if (fixture.legacyMfaSession) {
    const legacy = await post('/auth/refresh', undefined, { refreshToken: fixture.legacyMfaSession.refreshToken });
    assert.equal(legacy.sessionId, fixture.legacyMfaSession.id);
  }
  assert.ok(hasSession(owner) && hasSession(trader) && hasSession(worker) && hasSession(foreign));
  const id = owner.user.id;
  const token = owner.accessToken;
  await statusOf(undefined, 401);
  for (const denied of [trader, worker]) {
    await statusOf(denied.accessToken, 403);
    await post(mfa + '/setup', denied.accessToken, { currentPassword: fixture.password }, 403);
  }
  assert.deepEqual(await statusOf(token), { enabled: false, available: true, recoveryCodesRemaining: 0 });
  const key = process.env.OWNER_MFA_ENCRYPTION_KEY;
  delete process.env.OWNER_MFA_ENCRYPTION_KEY;
  try {
    assert.equal((await statusOf(token)).available, false);
    await post(mfa + '/setup', token, { currentPassword: fixture.password }, 503);
    assert.ok(hasSession(await login()));
  } finally { process.env.OWNER_MFA_ENCRYPTION_KEY = key; }

  await post(mfa + '/setup', token, { currentPassword: 'wrong' }, 400);
  const start = session => post(mfa + '/setup', session, { currentPassword: fixture.password });
  const expiredSetup = await start(token);
  await pool.query("UPDATE owner_mfa SET setup_expires_at = now() - interval '1 second' WHERE user_id = $1", [id]);
  await post(mfa + '/confirm', token, { code: await authenticatorCode(expiredSetup.secret) }, 400);
  const setup = await start(token);
  assert.ok(/^[A-Z2-7]{32}$/.test(setup.secret));
  assert.ok(setup.qrCode.startsWith('data:image/png;base64,'));
  const { rows: [pending] } = await pool.query('SELECT setup_secret FROM owner_mfa WHERE user_id = $1', [id]);
  assert.ok(pending.setup_secret && !pending.setup_secret.includes(setup.secret));
  for (const denied of [oldSession, foreign]) {
    await post(mfa + '/confirm', denied.accessToken, { code: await authenticatorCode(setup.secret) }, 400);
  }
  await post(mfa + '/confirm', token, { code: 'INVALID' }, 400);
  const { recoveryCodes } = await post(mfa + '/confirm', token, { code: await authenticatorCode(setup.secret, 30) });
  assert.equal(new Set(recoveryCodes).size, 8);
  assert.ok(recoveryCodes.every(code => /^(?:[a-f0-9]{8}-){3}[a-f0-9]{8}$/.test(code)));
  const { rows: [stored] } = await pool.query('SELECT secret, setup_secret, recovery_digests FROM owner_mfa WHERE user_id = $1', [id]);
  assert.ok(stored.secret && !stored.secret.includes(setup.secret) && !stored.setup_secret);
  assert.ok(recoveryCodes.every(code => stored.recovery_digests.includes(createHash('sha256').update(code.replaceAll('-', '')).digest('hex'))));
  assert.deepEqual(await statusOf(token), { enabled: true, available: true, recoveryCodesRemaining: 8 });
  assert.equal((await statusOf(foreign.accessToken)).enabled, false);
  await revoked(oldSession);
  assert.equal((await getSession(token)).length, 1);

  const ownerEmail = 'mfa-owner@example.test';
  await pool.query('UPDATE users SET verified_sign_in_email = $1, sign_in_email = $1 WHERE id = $2', [ownerEmail, id]);
  const phoneChallenge = await login();
  assert.deepEqual(Object.keys(phoneChallenge).sort(), ['challengeToken', 'expiresIn', 'status']);
  assert.equal(phoneChallenge.status, 'mfa_required');
  assert.equal((await getSession(token)).length, 1);
  await api('/auth/sessions', { token: phoneChallenge.challengeToken, status: 401 });
  await post('/auth/refresh', undefined, { refreshToken: phoneChallenge.challengeToken }, 401);
  await pool.query("UPDATE owner_mfa SET challenge_expires_at = now() - interval '1 second' WHERE user_id = $1", [id]);
  await complete(phoneChallenge, await authenticatorCode(setup.secret), 401);

  delete process.env.OWNER_MFA_ENCRYPTION_KEY;
  try { await login(undefined, undefined, 503); }
  finally { process.env.OWNER_MFA_ENCRYPTION_KEY = key; }
  const deviceId = randomUUID();
  const emailChallenge = await login({ email: ownerEmail }, undefined, 201, deviceId);
  const otp = await authenticatorCode(setup.secret);
  const outcomes = await Promise.all([complete(emailChallenge, otp, [201, 401]), complete(emailChallenge, otp, [201, 401])]);
  const verified = outcomes.find(hasSession);
  assert.ok(verified);
  assert.equal(outcomes.filter(hasSession).length, 1);
  assert.ok((await getSession(verified.accessToken)).some(row => row.deviceId === deviceId));
  assert.ok(hasSession(await post('/auth/refresh', undefined, { refreshToken: verified.refreshToken })));
  await complete(await login(), otp, 400);

  const recovery = await login();
  const recoveries = await Promise.all([
    complete(recovery, recoveryCodes[0], [201, 401]), complete(recovery, recoveryCodes[0], [201, 401]),
  ]);
  const recovered = recoveries.find(hasSession);
  assert.ok(recovered);
  assert.equal(recoveries.filter(hasSession).length, 1);
  await revoked(owner);
  await api('/auth/sessions', { token: verified.accessToken, status: 401 });
  assert.equal((await statusOf(recovered.accessToken)).recoveryCodesRemaining, 7);
  await complete(await login(), recoveryCodes[0], 400);

  const limited = await login();
  for (let attempt = 0; attempt < 3; attempt += 1) await complete(limited, 'INVALID', 400);
  await complete(limited, 'INVALID', 429);
  await login(undefined, undefined, 429);
  await pool.query("UPDATE owner_mfa SET attempt_window_expires_at = now() - interval '1 second' WHERE user_id = $1", [id]);
  await pool.query("UPDATE auth_sessions SET mfa_verified_at = now() - interval '11 minutes' WHERE id = $1", [recovered.sessionId]);
  await post(mfa + '/setup', recovered.accessToken, { currentPassword: fixture.password }, 403);
  const recent = await complete(await login(), recoveryCodes[1]);
  const replacement = await start(recent.accessToken);
  const replacementCodes = (await post(mfa + '/confirm', recent.accessToken,
    { code: await authenticatorCode(replacement.secret, 30) })).recoveryCodes;
  await complete(await login(), recoveryCodes[2], 400);

  const beforeReset = await login();
  const userPath = '/users/' + id;
  const { version } = await api(userPath, { token: recent.accessToken });
  const newPassword = randomBytes(20).toString('hex');
  await post(userPath + '/password-reset', recent.accessToken, { newPassword, expectedVersion: version });
  await revoked(recent);
  await complete(beforeReset, replacementCodes[0], 401);
  await login(undefined, fixture.password, 401);
  const afterReset = await login(undefined, newPassword);
  assert.equal(afterReset.status, 'mfa_required');
  const restored = await complete(afterReset, replacementCodes[0]);
  const activity = (await api('/auth/activity', { token: restored.accessToken })).items;
  for (const kind of ['auth.mfa_enabled', 'auth.mfa_replaced', 'auth.mfa_recovery_used']) {
    assert.ok(activity.some(eventKind(kind)));
  }
  const { rows: audit } = await pool.query("SELECT before, after FROM audit_events WHERE entity_id = $1 AND action LIKE 'auth.mfa_%'", [id]);
  assert.ok(audit.every(event => event.before === null && event.after === null));
  console.log('PASS owner MFA: opt-in setup, encrypted keys, tenant and role scope, password and OTP checks, challenge expiry and replay, throttling, recovery, replacement, and session enforcement.');
}

async function checkOwnerMfaBrowser(fixture, { owner, trader }, browser) {
  const { page, pageFor, path, present, click, capture } = browser;
  const section = '[aria-labelledby=owner-mfa-heading]';
  const dialog = '[role=dialog]';
  const signIn = async (tab, label) => {
    await path(tab, '/sign-in');
    await tab.locator('[name=identifier]').fill('0001');
    await tab.locator('[name=password]').fill(fixture.password);
    await click(tab, label);
  };

  for (const [locale, label] of [
    ['en', 'Set up authenticator'], ['ar', 'إعداد تطبيق المصادقة'], ['zh-Hans', '设置验证器'],
  ]) {
    const narrow = await pageFor(owner, locale, true);
    await narrow.setViewport({ width: 320, height: 844 });
    await path(narrow, '/settings');
    const row = section + ' button[aria-label="' + label + '"]';
    await narrow.waitForSelector(row);
    await narrow.click(row);
    await narrow.waitForSelector(dialog + ' [name=currentPassword]', { visible: true });
    assert.ok(await narrow.$eval(dialog, panel => panel.scrollWidth <= panel.clientWidth), locale + ' authenticator dialog overflow');
    await capture(narrow, 'settings-authenticator-' + locale);
    await narrow.keyboard.press('Escape');
    await narrow.waitForFunction(selector => document.activeElement.matches(selector), {}, row);
    await narrow.close();
  }
  await path(page, '/settings');
  const setupRow = section + ' button[aria-label="Set up authenticator"]';
  await page.waitForSelector(setupRow);
  await page.focus(setupRow);
  await page.keyboard.press('Enter');
  await page.waitForSelector(dialog + ' [name=currentPassword]');
  await page.keyboard.press('Escape');
  await page.waitForFunction(selector => document.activeElement.matches(selector), { timeout: 5000 }, setupRow);
  await page.keyboard.press('Enter');
  await page.locator(dialog + ' [name=currentPassword]').fill('incorrect');
  await click(page, 'Continue', dialog + ' button');
  await present(page, 'The current password is incorrect.', dialog);
  await page.locator(dialog + ' [name=currentPassword]').fill(fixture.password);
  await click(page, 'Continue', dialog + ' button');
  await page.waitForSelector(dialog + ' img[alt="Authenticator setup QR code"]');
  const secret = await page.$eval(dialog + ' input[readonly]', input => input.value);
  await page.locator(dialog + ' [name=code]').fill('00000');
  await click(page, 'Confirm authenticator', dialog + ' button');
  await present(page, 'That code did not work.', dialog);
  await page.locator(dialog + ' [name=code]').fill(await authenticatorCode(secret, 30));
  await click(page, 'Confirm authenticator', dialog + ' button');
  await present(page, 'Save these codes', dialog);
  const codes = await page.$$eval(dialog + ' li code', values => values.map(item => item.textContent));
  assert.equal(codes.length, 8);
  await click(page, 'Done', dialog + ' button');
  await present(page, 'Authenticator enabled', section);
  assert.ok(!(await page.evaluate(() => document.body.textContent.includes('Save these codes'))));

  const auth = await pageFor(undefined);
  await signIn(auth, 'Sign in');
  await present(auth, 'Verify your sign-in');
  assert.ok(await auth.evaluate(() => sessionStorage.getItem('jahez.office.session') === null));
  await auth.waitForFunction(() => document.activeElement?.name === 'code');
  await auth.locator('[name=code]').fill(await authenticatorCode(secret));
  await click(auth, 'Verify and sign in');
  await auth.waitForSelector('header button[data-profile-menu]');
  const beforeRefresh = await auth.browserContext().cookies();
  const refreshCookie = beforeRefresh.find(cookie => cookie.name === '__Host-jahez-office-refresh');
  assert.ok(refreshCookie?.httpOnly && refreshCookie.secure && refreshCookie.sameSite === 'Strict');
  assert.equal(await auth.evaluate(() => JSON.parse(sessionStorage.getItem('jahez.office.session')).session.refreshToken), undefined);
  await auth.evaluate(() => {
    const saved = JSON.parse(sessionStorage.getItem('jahez.office.session'));
    saved.session.expiresAt = Date.now() - 1;
    sessionStorage.setItem('jahez.office.session', JSON.stringify(saved));
  });
  await auth.reload({ waitUntil: 'domcontentloaded' });
  await auth.waitForSelector('header button[data-profile-menu]');
  const afterRefresh = (await auth.browserContext().cookies()).find(cookie => cookie.name === refreshCookie.name);
  assert.ok(afterRefresh && afterRefresh.value !== refreshCookie.value);
  await auth.close();

  for (const [locale, signInLabel, challengeTitle] of [
    ['en', 'Sign in', 'Verify your sign-in'], ['ar', 'تسجيل الدخول', 'التحقق من تسجيل الدخول'],
    ['zh-Hans', '登录', '验证登录'],
  ]) {
    const narrow = await pageFor(undefined, locale, true);
    await narrow.setViewport({ width: 320, height: 844 });
    await signIn(narrow, signInLabel);
    await present(narrow, challengeTitle, 'h1');
    assert.equal(await narrow.evaluate(() => document.documentElement.dir), locale === 'ar' ? 'rtl' : 'ltr');
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    await narrow.close();
  }

  const recovery = await pageFor(undefined);
  await signIn(recovery, 'Sign in');
  await click(recovery, 'Use a recovery code');
  await recovery.locator('[name=code]').fill(codes[0]);
  await click(recovery, 'Verify and sign in');
  await recovery.waitForSelector('header button[data-profile-menu]');
  await path(recovery, '/settings');
  await present(recovery, '7 recovery codes remaining', section);
  await recovery.close();

  const denied = await pageFor(trader);
  await path(denied, '/settings');
  await present(denied, 'Profile details');
  assert.equal(await denied.$(section), null);
  await denied.close();
  console.log('PASS Chrome owner MFA: keyboard setup, QR and manual key, single display of recovery codes, authenticator and recovery sign-in, owner-only settings, and narrow English, Arabic RTL and Chinese.');
}

module.exports = { checkOwnerMfa, checkOwnerMfaBrowser };
