const assert = require('node:assert/strict');
const { randomUUID, randomBytes, createHash } = require('node:crypto');

const invites = '/settings/invitations';
const acceptPath = '/auth/invitations/accept';
const password = () => randomBytes(20).toString('hex');
const body = (n, warehouseId, role = 'trader') => ({
  email: 'invite-' + n + '@example.test', phone: '+120255501' + String(n).padStart(2, '0'),
  role, warehouseIds: [warehouseId], clientOperationId: randomUUID(),
});

function linkToken(mail, email) {
  const link = new URL(mail.invitationLink(email));
  assert.equal(link.origin, 'https://office.example.test');
  assert.equal(link.pathname, '/accept-invitation');
  assert.equal(link.search, '');
  const token = new URLSearchParams(link.hash.slice(1)).get('token');
  assert.match(token, /^[A-Za-z0-9_-]{43}$/);
  return token;
}

async function checkStaffInvitations(api, fixture, pool, mail) {
  const login = (identity, secret = fixture.password, status = 201) =>
    api('/auth/login', { json: { ...identity, password: secret }, status });
  const [owner, trader, worker, foreign] = await Promise.all(['0001', '0006', '0003', '0004'].map(phone => login({ phone })));
  const ownerToken = owner.accessToken;
  const create = (json, token = ownerToken, status = 201) => api(invites, { token, json, status });
  const command = (id, action, status = 200, token = ownerToken) =>
    api(invites + '/' + id + '/' + action, { token, method: 'POST', status });
  const accept = (token, secret = password(), status = 201, extra = {}) =>
    api(acceptPath, { json: { token, name: 'Invitation test account', password: secret, ...extra }, status });
  const list = (token = ownerToken, query = '') => api(invites + query, { token });

  await api(invites, { status: 401 });
  for (const token of [trader.accessToken, worker.accessToken]) {
    await api(invites, { token, status: 403 });
    await create(body(70, fixture.warehouse), token, 403);
  }
  await create({ ...body(70, fixture.warehouse), role: 'invalid' }, ownerToken, 400);
  await create({ ...body(70, fixture.warehouse), warehouseIds: [] }, ownerToken, 400);
  assert.equal((await create({ ...body(70, fixture.warehouse), phone: '12345' }, ownerToken, 400)).code, 'INVALID_INVITATION_PHONE');
  const foreignWarehouses = await api('/auth/workspace', { token: foreign.accessToken });
  await create(body(70, foreignWarehouses.warehouses[0].id), ownerToken, 400);
  await pool.query('DELETE FROM memberships WHERE user_id = $1 AND warehouse_id = $2', [owner.user.id, fixture.unassigned]);
  await create(body(70, fixture.unassigned), ownerToken, 400);

  const mailOrigin = process.env.STAFF_INVITATION_ORIGIN;
  delete process.env.STAFF_INVITATION_ORIGIN;
  try {
    assert.equal((await list()).emailAvailable, false);
    await create(body(70, fixture.warehouse), ownerToken, 503);
    assert.equal(mail.invitationAttempts('invite-70@example.test'), 0);
  } finally { process.env.STAFF_INVITATION_ORIGIN = mailOrigin; }

  const first = body(71, fixture.warehouse);
  const [one, replay] = await Promise.all([create(first), create(first)]);
  assert.equal(one.id, replay.id);
  assert.equal((await list()).items.find(row => row.id === one.id).delivery, 'sent');
  assert.equal(mail.invitationAttempts(first.email), 1);
  assert.ok(!('token' in one) && !('tokenDigest' in one));
  const token = linkToken(mail, first.email);
  const officeMessage = mail.invitationMessage(first.email);
  assert.equal(officeMessage.subject, 'Your Jahez Office invitation');
  assert.ok(officeMessage.html.includes('You’re invited to join Jahez Office'));
  assert.ok(officeMessage.html.includes('Synthetic pilot'));
  assert.ok(officeMessage.html.includes(`href="${mail.invitationLink(first.email)}"`));
  assert.ok(officeMessage.text.includes(first.phone));
  const stored = await pool.query("SELECT encode(token_digest,'hex') AS digest FROM staff_invitations WHERE id = $1", [one.id]);
  assert.equal(stored.rows[0].digest, createHash('sha256').update(token).digest('hex'));
  await create({ ...first, role: 'worker' }, ownerToken, 409);
  await create({ ...first, clientOperationId: randomUUID() }, ownerToken, 409);
  await command(one.id, 'revoke', 404, foreign.accessToken);
  assert.deepEqual((await list(foreign.accessToken)).items, []);

  await login({ email: first.email }, undefined, 401);
  const ownPassword = password();
  const results = await Promise.all([
    accept(token, ownPassword, [201, 400], { role: 'owner', tenantId: foreign.user.tenantId, warehouseIds: [fixture.unassigned] }),
    accept(token, ownPassword, [201, 400]),
  ]);
  assert.equal(results.filter(item => item.role === 'trader').length, 1);
  await accept(token, password(), 400);
  const joined = await login({ email: first.email }, ownPassword);
  assert.equal(joined.user.role, 'trader');
  assert.equal(joined.user.tenantId, owner.user.tenantId);
  assert.equal((await login({ phone: first.phone }, ownPassword)).user.id, joined.user.id);
  await api('/warehouses/' + fixture.warehouse, { token: joined.accessToken });
  await api('/warehouses/' + fixture.unassigned, { token: joined.accessToken, status: 403 });
  await api(invites, { token: joined.accessToken, status: 403 });
  const accepted = (await list()).items.find(item => item.id === one.id);
  assert.equal(accepted.status, 'accepted');
  assert.equal(accepted.acceptedUserId, joined.user.id);
  await create({ ...first, clientOperationId: randomUUID() }, ownerToken, 409);
  await command(one.id, 'revoke', 400);

  if (fixture.legacyInvitation) {
    const legacy = fixture.legacyInvitation;
    const pending = (await list()).items.find(row => row.email === legacy.email);
    assert.equal(pending.phone, legacy.phone);
    assert.equal(pending.status, 'pending');
    const secret = password();
    assert.equal((await accept(legacy.token, secret)).role, 'trader');
    assert.equal((await login({ phone: legacy.phone }, secret)).user.id, (await login({ email: legacy.email }, secret)).user.id);
  }

  const { phone: _unusedPhone, ...emailOnly } = body(76, fixture.warehouse);
  const emailInvite = await create(emailOnly);
  assert.equal(emailInvite.phone, null);
  assert.equal((await create({ ...emailOnly, phone: null })).id, emailInvite.id);
  assert.equal((await create({ ...emailOnly, phone: '  ' })).id, emailInvite.id);
  assert.equal(mail.invitationAttempts(emailOnly.email), 1);
  await create({ ...emailOnly, clientOperationId: randomUUID() }, ownerToken, 409);
  const additionalEmail = { ...body(77, fixture.warehouse, 'owner'), phone: null };
  const otherEmailInvite = await create(additionalEmail);
  assert.equal(otherEmailInvite.phone, null);
  for (const invite of [emailOnly, additionalEmail]) {
    const secret = password();
    assert.equal((await accept(linkToken(mail, invite.email), secret)).role, invite.role);
    const joined = await login({ email: invite.email }, secret);
    const account = await api('/users/' + joined.user.id, { token: ownerToken });
    assert.equal(account.phone, null);
    assert.equal(account.signInEmail, invite.email);
  }

  const expire = body(72, fixture.warehouse);
  const expired = await create(expire);
  await pool.query("UPDATE staff_invitations SET expires_at = now() - interval '1 second' WHERE id = $1", [expired.id]);
  await accept(linkToken(mail, expire.email), password(), 400);
  assert.equal((await list()).items.find(item => item.id === expired.id).status, 'expired');

  const revoke = body(73, fixture.warehouse);
  const revocable = await create(revoke);
  assert.equal((await command(revocable.id, 'revoke')).status, 'revoked');
  await accept(linkToken(mail, revoke.email), password(), 400);
  assert.equal((await command(revocable.id, 'revoke')).status, 'revoked');

  const retry = body(74, fixture.warehouse, 'worker');
  mail.failOnce();
  const failure = await create(retry);
  assert.equal(failure.delivery, 'failed');
  assert.equal(mail.invitationLink(retry.email), undefined);
  assert.equal((await create(retry)).id, failure.id);
  assert.equal(mail.invitationAttempts(retry.email), 1);
  await command(failure.id, 'resend', 429);
  const canResend = () => pool.query("UPDATE staff_invitations SET sent_at = now() - interval '2 minutes' WHERE id = $1", [failure.id]);
  await canResend();
  assert.equal((await command(failure.id, 'resend')).delivery, 'sent');
  const oldToken = linkToken(mail, retry.email);
  await canResend();
  await command(failure.id, 'resend');
  await accept(oldToken, password(), 400);
  const mobilePassword = password();
  assert.equal((await accept(linkToken(mail, retry.email), mobilePassword)).role, 'worker');
  assert.equal((await login({ phone: retry.phone }, mobilePassword)).user.role, 'worker');
  await login({ email: retry.email }, mobilePassword, 401);
  const workerEmail = await api('/auth/login/worker-email', { status: 201,
    json: { email: retry.email, password: mobilePassword, tenantId: owner.user.tenantId, deviceId: randomUUID() } });
  assert.equal(workerEmail.user.role, 'worker');

  const emailWorker = { ...body(78, fixture.warehouse, 'worker'), phone: null };
  const workerInvite = await create(emailWorker);
  const workerMessage = mail.invitationMessage(emailWorker.email);
  assert.equal(workerMessage.subject, 'Your Jahez Worker Mobile invitation');
  assert.ok(workerMessage.html.includes('You’re invited to join the warehouse team'));
  assert.ok(workerMessage.html.includes('open Jahez Worker Mobile and sign in'));
  assert.ok(workerMessage.text.includes('with this email address and the password you create.'));
  const expiryLine = workerMessage.text.split('\n').find(line => line.startsWith('Expires '));
  assert.match(expiryLine, /China time$/);
  await pool.query("UPDATE staff_invitations SET sent_at = now() - interval '2 minutes' WHERE id = $1", [workerInvite.id]);
  const originalLink = linkToken(mail, emailWorker.email);
  assert.equal((await command(workerInvite.id, 'resend')).phone, null);
  assert.ok(mail.invitationMessage(emailWorker.email).text.includes(expiryLine));
  await accept(originalLink, password(), 400);
  const workerPassword = password();
  assert.equal((await accept(linkToken(mail, emailWorker.email), workerPassword)).role, 'worker');
  await login({ email: emailWorker.email }, workerPassword, 401);
  const mobile = await api('/auth/login/worker-email', { status: 201,
    json: { email: emailWorker.email, password: workerPassword, tenantId: owner.user.tenantId, deviceId: randomUUID() } });
  assert.equal(mobile.user.role, 'worker');
  assert.equal((await api('/users/' + mobile.user.id, { token: ownerToken })).phone, null);
  await api('/warehouses/' + fixture.warehouse, { token: mobile.accessToken });
  await api('/warehouses/' + fixture.unassigned, { token: mobile.accessToken, status: 403 });

  const lost = body(75, fixture.warehouse);
  const lostInvite = await create(lost);
  await pool.query('DELETE FROM memberships WHERE user_id = $1 AND warehouse_id = $2', [owner.user.id, fixture.warehouse]);
  await accept(linkToken(mail, lost.email), password(), 400);
  await pool.query('INSERT INTO memberships(tenant_id, user_id, warehouse_id) VALUES ($1,$2,$3)',
    [owner.user.tenantId, owner.user.id, fixture.warehouse]);
  await command(lostInvite.id, 'revoke');

  const { rows } = await pool.query(
    "SELECT action, before, after FROM audit_events WHERE entity = 'staff_invitation' AND entity_id = $1 ORDER BY created_at",
    [one.id],
  );
  assert.deepEqual(rows.map(row => row.action), ['staff_invitation.created', 'staff_invitation.accepted']);
  assert.ok(rows.every(row => row.before === null && row.after === null));
  console.log('PASS invitations: simulated mail, email-only and phone-enabled accounts, owner and tenant scope, operation replay, expiry, resend rotation, revoked and stale scope denial, concurrent single use, audit, Office and Worker credentials.');
}

async function checkInvitationBrowser(page, browser, owner, trader, mail) {
  const { pageFor, path, present, click, capture } = browser;
  const section = '[aria-labelledby=staff-invitations-heading]';
  const tab = 'main a[href="/settings?tab=invitations"]';
  const route = '/settings?tab=invitations';
  const dialog = '[role=dialog]';
  const checkLayout = async page => {
    await page.waitForSelector(dialog + ' input[type=checkbox]');
    return page.$eval(dialog, panel => {
      const center = element => {
        const rect = element.getBoundingClientRect();
        return rect.top + rect.height / 2;
      };
      const inputs = [...panel.querySelectorAll('input[name=email], input[name=phone]')];
      const iconsCentered = inputs.every(input => {
        const icon = input.parentElement.querySelector('svg');
        return Math.abs(center(input) - center(icon)) <= 1;
      });
      const footer = panel.querySelector('.office-dialog-actions').getBoundingClientRect();
      const body = panel.querySelector('.office-dialog-body');
      body.scrollTop = body.scrollHeight;
      const lastWarehouse = [...body.querySelectorAll('input[type=checkbox]')].at(-1).getBoundingClientRect();
      const bodyBottom = body.getBoundingClientRect().bottom;
      body.scrollTop = 0;
      return iconsCentered && panel.scrollWidth <= panel.clientWidth &&
        lastWarehouse.bottom <= bodyBottom && bodyBottom <= footer.top &&
        footer.bottom <= panel.getBoundingClientRect().bottom && footer.bottom <= innerHeight;
    });
  };
  for (const [locale, label] of [['en','Invite staff'], ['ar','دعوة موظف'], ['zh-Hans','邀请员工']]) {
    const narrow = await pageFor(owner, locale, true);
    await narrow.setViewport({ width: 320, height: 520 });
    await path(narrow, route);
    assert.equal(await narrow.$eval(tab, link => link.getAttribute('aria-current')), 'page');
    assert.equal(await narrow.$('[aria-labelledby=users-access-heading]'), null);
    await click(narrow, label, section + ' button');
    await narrow.waitForSelector('[role=dialog] [name=email]', { visible: true });
    assert.equal(await narrow.$eval('[role=dialog] [name=phone]', input => input.required), false);
    assert.ok(await checkLayout(narrow), locale + ' invitation icons and footer');
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth &&
      document.querySelector('[role=dialog]').getBoundingClientRect().width <= innerWidth), locale);
    assert.equal(await narrow.evaluate(() => document.documentElement.dir), locale === 'ar' ? 'rtl' : 'ltr');
    await capture(narrow, 'settings-invite-' + locale);
    await narrow.close();
  }

  await path(page, '/settings?tab=users');
  assert.equal(await page.$(section), null);
  await page.focus(tab);
  await page.keyboard.press('Enter');
  await page.waitForSelector(section);
  assert.equal(await page.$eval(tab, link => link.getAttribute('aria-current')), 'page');
  assert.equal(await page.$('[aria-labelledby=users-access-heading]'), null);
  await click(page, 'Invite staff', section + ' button');
  await page.waitForSelector('[role=dialog] [name=email]', { visible: true });
  assert.ok(await checkLayout(page), 'desktop invitation icons and footer');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => document.activeElement?.textContent.trim() === 'Invite staff', { timeout: 5000 })
    .catch(cause => { throw new Error('Invitation trigger did not regain focus', { cause }); });
  await page.keyboard.press('Enter');
  const email = 'invited-from-browser@example.test';
  await page.locator(dialog + ' [name=email]').fill(email);
  await page.click(dialog + ' fieldset input[type=checkbox]');
  await click(page, 'Send invitation', dialog + ' button');
  await present(page, email, section);
  await present(page, 'Email accepted for delivery', section);

  const recipient = await pageFor(undefined);
  const link = new URL(mail.invitationLink(email));
  const target = link.pathname + link.hash;
  await path(recipient, target);
  await recipient.waitForFunction(() => !location.hash && document.querySelector('[name=newPassword]'), { timeout: 5000 })
    .catch(cause => { throw new Error('Invitation form did not open and remove the URL fragment', { cause }); });
  const ownPassword = password();
  await recipient.locator('[name=name]').fill('Invited Browser Trader');
  await recipient.locator('[name=newPassword]').fill(ownPassword);
  await recipient.locator('[name=confirmPassword]').fill(ownPassword);
  await click(recipient, 'Accept staff invitation');
  await present(recipient, 'Invitation accepted');
  await present(recipient, 'Sign in with your invitation email');
  await path(page, route);
  await present(page, 'Accepted', section);

  await path(recipient, '/sign-in');
  await path(recipient, target);
  await recipient.locator('[name=name]').fill('Duplicate');
  await recipient.locator('[name=newPassword]').fill(ownPassword);
  await recipient.locator('[name=confirmPassword]').fill(ownPassword);
  await click(recipient, 'Accept staff invitation');
  await present(recipient, 'This invitation link is invalid');
  await path(recipient, '/sign-in');
  await recipient.locator('[name=identifier]').fill(email);
  await recipient.locator('[name=password]').fill(ownPassword);
  await click(recipient, 'Sign in');
  await recipient.waitForSelector('header button[data-profile-menu]');
  await recipient.close();
  const pending = 'pending-browser-invitation@example.test';
  await click(page, 'Invite staff', section + ' button');
  await page.locator(dialog + ' [name=email]').fill(pending);
  await page.locator(dialog + ' [name=phone]').fill('+12025550192');
  await page.click(dialog + ' fieldset input[type=checkbox]');
  await click(page, 'Send invitation', dialog + ' button');
  const menu = section + ' button[aria-label="Actions for ' + pending + '"]';
  await page.waitForSelector(menu);
  await page.click(menu);
  await click(page, 'Resend invitation', '[role=menuitem]');
  await present(page, pending, dialog);
  await page.keyboard.press('Escape');
  await page.waitForFunction(selector => document.activeElement.matches(selector), {}, menu);
  await page.click(menu);
  await click(page, 'Revoke invitation', '[role=menuitem]');
  await click(page, 'Revoke invitation', dialog + ' button');
  await present(page, 'Revoked', section);
  const denied = await pageFor(trader);
  await path(denied, route);
  await present(denied, 'Profile details');
  assert.equal(await denied.$(section), null);
  assert.equal(await denied.$(tab), null);
  await denied.close();
  console.log('PASS Chrome email-only staff invitation, keyboard focus, acceptance, email sign-in, reused link denial, trader denial and narrow EN/AR/ZH.');
}

module.exports = { checkStaffInvitations, checkInvitationBrowser };
