const assert = require('node:assert/strict');
const { randomBytes } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');

const recoveryPath = '/auth/password/recovery';
const resetPath = '/auth/password/reset';
const changePath = '/auth/password/change';
const nextPassword = () => randomBytes(20).toString('hex');

async function until(read) {
  for (let attempt = 0; attempt < 100; attempt++) {
    const result = await read();
    if (result) return result;
    await delay(150);
  }
  throw new Error('Password recovery job did not finish');
}

async function checkOfficePasswords(api, fixture, mail, pool) {
  const login = (phone, password = fixture.password, status = 201) =>
    api('/auth/login', { json: { phone, password }, status });
  const change = (session, currentPassword, newPassword, status = 204) =>
    api(changePath, { token: session.accessToken, json: { currentPassword, newPassword }, status });
  const request = (email, tenantId) => api(recoveryPath, { json: { email, tenantId }, status: 202 });
  const reset = (token, newPassword, status = 204) => api(resetPath, { json: { token, newPassword }, status });
  const setEmail = (session, email) =>
    pool.query('UPDATE users SET verified_sign_in_email = $1, sign_in_email = $1 WHERE id = $2', [email, session.user.id]);
  const getToken = async email => {
    const link = new URL(await until(() => mail.link(email)));
    assert.equal(link.origin, 'https://office.example.test');
    assert.equal(link.pathname, '/reset-password');
    assert.equal(link.search, '');
    const token = new URLSearchParams(link.hash.slice(1)).get('token');
    assert.match(token, /^[a-zA-Z0-9_-]{43}$/);
    return token;
  };
  const assertRevoked = async session => {
    await api('/auth/sessions', { token: session.accessToken, status: 401 });
    await api('/auth/refresh', { json: { refreshToken: session.refreshToken }, status: 401 });
  };
  const [owner, trader, otherSession, worker, otherCompany] = await Promise.all(['0001', '0002', '0002', '0003', '0004'].map(phone => login(phone)));
  const tenant = trader.user.tenantId;
  const initialEmail = 'before-change@example.test';
  await setEmail(trader, initialEmail);
  const unknown = await request('unknown@example.test');
  assert.deepEqual(unknown, await request(initialEmail));
  const initialToken = await getToken(initialEmail);
  await request(initialEmail);
  assert.equal(mail.attempts(initialEmail), 1);
  assert.equal(mail.attempts('unknown@example.test'), 0);
  await change(trader, 'incorrect', nextPassword(), 400);
  await change(trader, fixture.password, fixture.password, 400);
  await change(trader, fixture.password, 'short', 400);
  await change(worker, fixture.password, nextPassword(), 403);
  const changed = nextPassword();
  await change(trader, fixture.password, changed);
  await assertRevoked(trader);
  await assertRevoked(otherSession);
  await login('0002', fixture.password, 401);
  await reset(initialToken, nextPassword(), 400);
  const changedSession = await login('0002', changed);

  const outageEmail = 'outage@example.test';
  await setEmail(trader, outageEmail);
  mail.failOnce();
  assert.deepEqual(await request(outageEmail), unknown);
  await until(() => mail.attempts(outageEmail));
  assert.equal(mail.link(outageEmail), undefined);
  await api('/auth/sessions', { token: changedSession.accessToken });

  const expiredEmail = 'expired@example.test';
  await setEmail(trader, expiredEmail);
  await request(expiredEmail);
  const expired = await getToken(expiredEmail);
  await pool.query(`UPDATE office_password_resets SET issued_at = now() - interval '31 minutes',
    expires_at = now() - interval '1 minute' WHERE user_id = $1`, [trader.user.id]);
  await reset(expired, nextPassword(), 400);

  const sharedEmail = 'shared-recovery@example.test';
  await setEmail(trader, sharedEmail);
  await setEmail(otherCompany, sharedEmail);
  assert.deepEqual(await request(sharedEmail), unknown);
  await until(async () => Number((await pool.query(
    "SELECT count(*) FROM pgboss.job WHERE name = 'account.password_recovery' AND singleton_key LIKE '%:all' AND state = 'completed'",
  )).rows[0].count) >= 5);
  assert.equal(mail.attempts(sharedEmail), 0);
  await request(sharedEmail, tenant);
  const token = await getToken(sharedEmail);
  const stored = (await pool.query(
    'SELECT user_id, encode(token_digest, $1) AS digest FROM office_password_resets WHERE user_id = $2',
    ['hex', trader.user.id],
  )).rows[0];
  assert.equal(stored.user_id, trader.user.id);
  assert.equal(stored.digest.length, 64);
  assert.notEqual(stored.digest, token);
  assert.ok(!(await pool.query("SELECT id FROM pgboss.job WHERE name = 'account.password_recovery' AND (data::text LIKE $1 OR data::text LIKE $2)",
    ['%' + sharedEmail + '%', '%' + token + '%'])).rows.length);
  await reset(token, changed, 400);
  const recovered = nextPassword();
  const results = await Promise.all([reset(token, recovered, [204, 400]), reset(token, recovered, [204, 400])]);
  assert.equal(results.filter(result => result === undefined).length, 1);
  await reset(token, nextPassword(), 400);
  await assertRevoked(changedSession);
  await api('/auth/sessions', { token: otherCompany.accessToken });
  const recoveredSession = await login('0002', recovered);
  await login('0002', changed, 401);

  const adminResetEmail = 'owner-fallback@example.test';
  await setEmail(trader, adminResetEmail);
  await request(adminResetEmail);
  const invalidatedByOwner = await getToken(adminResetEmail);
  const user = await api('/users/' + trader.user.id, { token: owner.accessToken });
  const ownerResetPassword = nextPassword();
  await api('/users/' + trader.user.id + '/password-reset', {
    token: owner.accessToken, status: 201, json: { expectedVersion: user.version, newPassword: ownerResetPassword },
  });
  await reset(invalidatedByOwner, nextPassword(), 400);
  await assertRevoked(recoveredSession);
  await login('0002', ownerResetPassword);
  await login('0003');
  const { rows: [audit] } = await pool.query(
    `SELECT count(*)::int AS count, bool_and(before IS NULL AND after IS NULL) AS redacted
     FROM audit_events WHERE entity_id = $1 AND action IN ('user.password_changed', 'user.password_recovered')`,
    [trader.user.id],
  );
  assert.deepEqual(audit, { count: 2, redacted: true });
  console.log('PASS password change and recovery: stable response, provider failure, throttle, expiry, tenant isolation, single use, audit and session revocation, owner reset and phone compatibility.');
}

async function checkPasswordBrowser(page, fixture, browser, mail, verifiedEmail, owner) {
  const { pageFor, path, present, click, capture } = browser;
  const dialog = '[role="dialog"]';
  const changed = nextPassword();
  const recovered = nextPassword();

  const labels = { en: 'Change password', ar: 'تغيير كلمة المرور', 'zh-Hans': '修改密码' };
  for (const [locale, changeLabel] of Object.entries(labels)) {
    const narrow = await pageFor(owner, locale, true);
    await narrow.setViewport({ width: 320, height: 844 });
    for (const [route, field] of [
      ['/forgot-password', 'input[name=email]'],
      ['/reset-password#token=' + 'a'.repeat(43), '[name=newPassword]'],
      ['/settings', dialog + ' [name=currentPassword]'],
    ]) {
      await path(narrow, route);
      if (route === '/settings') {
        const row = 'main button[aria-label="' + changeLabel + '"]';
        await narrow.waitForSelector(row);
        await narrow.click(row);
      }
      await narrow.waitForSelector(field, { visible: true });
      const layout = await narrow.evaluate(selector => ({
        direction: document.documentElement.dir,
        fits: document.documentElement.scrollWidth <= innerWidth &&
          (document.querySelector(selector)?.getBoundingClientRect().width ?? 0) <= innerWidth,
      }), dialog);
      assert.deepEqual(layout, { direction: locale === 'ar' ? 'rtl' : 'ltr', fits: true });
      if (route === '/settings') await capture(narrow, 'settings-password-' + locale);
    }
    await narrow.close();
  }

  await path(page, '/settings');
  const row = 'main button[aria-label="Change password"]';
  await page.waitForSelector(row);
  await page.focus(row);
  await page.keyboard.press('Enter');
  await page.waitForSelector(dialog + ' [name=currentPassword]');
  await page.keyboard.press('Escape');
  await page.waitForFunction(selector => document.activeElement.matches(selector), {}, row);
  await page.keyboard.press('Enter');
  await page.locator(dialog + ' [name=currentPassword]').fill('incorrect');
  await page.locator(dialog + ' [name=newPassword]').fill(changed);
  await page.locator(dialog + ' [name=confirmPassword]').fill('mismatching-password');
  await click(page, 'Change password', dialog + ' button');
  await present(page, 'The passwords do not match.', dialog);
  await page.locator(dialog + ' [name=confirmPassword]').fill(changed);
  await click(page, 'Change password', dialog + ' button');
  await present(page, 'The current password is incorrect.', dialog);
  await page.locator(dialog + ' [name=currentPassword]').fill(fixture.password);
  await click(page, 'Change password', dialog + ' button');
  await page.waitForSelector('[name=identifier]');

  const recovery = await pageFor(undefined);
  await path(recovery, '/sign-in');
  await click(recovery, 'Forgot password?', 'main a');
  await recovery.locator('[name=email]').fill(verifiedEmail);
  await click(recovery, 'Send reset link');
  await present(recovery, 'If this email is eligible');
  const link = new URL(await until(() => mail.link(verifiedEmail)));
  const resetURL = link.pathname + link.hash;
  await path(recovery, resetURL);
  await recovery.waitForFunction(() => !location.hash && document.querySelector('[name=newPassword]'));
  await recovery.locator('[name=newPassword]').fill(recovered);
  await recovery.locator('[name=confirmPassword]').fill(recovered);
  await click(recovery, 'Reset password');
  await present(recovery, 'Sign in with your new password.');
  await click(recovery, 'Back to sign in', 'main a');
  await recovery.locator('[name=identifier]').fill('0001');
  await recovery.locator('[name=password]').fill(recovered);
  await click(recovery, 'Sign in');
  await recovery.waitForSelector('button[aria-label="Account menu"]');

  const replayPage = await pageFor(undefined);
  await path(replayPage, resetURL);
  await replayPage.locator('[name=newPassword]').fill(changed);
  await replayPage.locator('[name=confirmPassword]').fill(changed);
  await click(replayPage, 'Reset password');
  await present(replayPage, 'This link is invalid or has expired.');
  await replayPage.close();
  await recovery.close();
  console.log('PASS Chrome password change and recovery, keyboard focus, mismatch, narrow EN/AR/ZH, fragment removal, replay denial and phone sign-in.');
}

module.exports = { checkOfficePasswords, checkPasswordBrowser };
