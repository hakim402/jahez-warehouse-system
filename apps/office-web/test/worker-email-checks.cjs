const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkManagedSignIn(api, fixture, pool, mail) {
  const login = (identity, status = 201, worker = false) => api(worker ? '/auth/login/worker-email' : '/auth/login', {
    status, json: { password: fixture.password, deviceId: randomUUID(), ...identity },
  });
  const [owner, trader, worker, other] = await Promise.all(['0001', '0002', '0003', '0004'].map(phone => login({ phone })));
  const tenantId = owner.user.tenantId;
  const read = id => api('/users/' + id, { token: owner.accessToken });
  const save = (user, changes, status = 200, token = owner.accessToken) => api('/users/' + user.id, {
    token, status, method: 'PATCH', json: { expectedVersion: user.version, ...changes },
  });
  const add = (changes, status = 201, token = owner.accessToken) => api('/users', { token, status, json: {
    name: 'Synthetic staff account', role: 'trader', warehouseIds: [fixture.warehouse],
    initialPassword: fixture.password, ...changes,
  } });
  const emailLogin = (email, status = 201, worker = false) => login({ email, tenantId }, status, worker);

  mail.setAvailable(false);
  if (fixture.legacyWorkerEmails) {
    const { suggested, verified, duplicate } = fixture.legacyWorkerEmails;
    assert.equal((await emailLogin(suggested, 201, true)).user.id, worker.user.id);
    assert.equal((await emailLogin(verified, 201, true)).user.id, (await login({ phone: '0005' })).user.id);
    await emailLogin(duplicate, 401, true);
  }
  if (fixture.legacyOfficeEmails) {
    const { staged, verified, conflict } = fixture.legacyOfficeEmails;
    assert.equal((await emailLogin(verified)).user.id, owner.user.id);
    assert.equal((await emailLogin(staged)).user.id, trader.user.id);
    assert.equal((await read((await login({ phone: '0006' })).user.id)).suggestedSignInEmail, conflict);
    assert.equal((await emailLogin(conflict, 201, true)).user.id, worker.user.id);
    const migrated = await pool.query('SELECT verified_sign_in_email FROM users WHERE id = $1', [trader.user.id]);
    assert.equal(migrated.rows[0].verified_sign_in_email, null);
    const recovery = await pool.query(
      'SELECT id FROM auth_find_recovery_account(sha256($1::text::bytea), $2)', [verified, tenantId],
    );
    assert.deepEqual(recovery.rows, [{ id: owner.user.id }]);
  }

  assert.equal((await add({}, 400)).code, 'SIGN_IN_IDENTIFIER_REQUIRED');
  await add({ signInEmail: 'bad-email' }, 400);
  await add({ signInEmail: 'blocked@example.test' }, 403, trader.accessToken);
  const staffEmail = 'trader-login@example.test';
  const { user: staff } = await add({ signInEmail: staffEmail.toUpperCase() });
  assert.equal(staff.phone, null);
  assert.equal(staff.signInEmail, staffEmail);
  const staffLogin = await emailLogin(staffEmail);
  assert.equal(staffLogin.user.id, staff.id);
  assert.equal((await api('/auth/profile', { token: staffLogin.accessToken })).signInEmail, staffEmail);
  const deviceId = randomUUID();
  const deviceLogin = await login({ email: staffEmail, tenantId, deviceId });
  const { rows: [session] } = await pool.query('SELECT device_id FROM auth_sessions WHERE id = $1', [deviceLogin.sessionId]);
  assert.equal(session.device_id, deviceId);
  await login({ email: staffEmail, tenantId, password: 'wrong' }, 401);
  await login({ email: staffEmail, tenantId: other.user.tenantId }, 401);
  await emailLogin(staffEmail, 401, true);
  assert.equal((await add({ signInEmail: staffEmail, role: 'worker' }, 409)).code, 'EMAIL_CONFLICT');
  await save(staff, { signInEmail: null }, 400);
  await save(staff, { signInEmail: null }, 404, other.accessToken);
  await save(staff, { signInEmail: null }, 403, staffLogin.accessToken);
  const newEmail = 'updated-trader@example.test';
  const { user: updated } = await save(staff, { signInEmail: newEmail, phone: '0040-trader' });
  await emailLogin(staffEmail, 401);
  assert.equal((await emailLogin(newEmail)).user.id, staff.id);
  assert.equal((await login({ phone: '0040-trader' })).user.id, staff.id);
  const { user: disabled } = await save(updated, { active: false });
  await emailLogin(newEmail, 401);
  const { user: enabled } = await save(disabled, { active: true });
  const { user: converted } = await save(enabled, { role: 'worker', phone: null });
  assert.equal(converted.signInEmail, newEmail);
  assert.equal((await emailLogin(newEmail, 201, true)).user.id, staff.id);
  await emailLogin(newEmail, 401);
  const { user: promoted } = await save(converted, { role: 'trader' });
  assert.equal((await emailLogin(newEmail)).user.id, promoted.id);

  const { user: emailWorker } = await add({ role: 'worker', signInEmail: 'new-worker@example.test' });
  assert.equal((await emailLogin(emailWorker.signInEmail, 201, true)).user.id, emailWorker.id);
  const { user: phoneWorker } = await add({ role: 'worker', phone: '0040-worker' });
  assert.equal((await login({ phone: phoneWorker.phone })).user.id, phoneWorker.id);
  const { user: bothWorker } = await save(phoneWorker, { signInEmail: 'both-worker@example.test' });
  assert.equal((await emailLogin(bothWorker.signInEmail, 201, true)).user.id, bothWorker.id);
  assert.equal((await login({ phone: bothWorker.phone })).user.id, bothWorker.id);
  await api('/auth/worker-email', { token: worker.accessToken, status: 404 });

  const createdOwnerEmail = 'new-owner@example.test';
  const { user: createdOwner } = await add({ role: 'owner', signInEmail: createdOwnerEmail });
  assert.equal((await emailLogin(createdOwnerEmail)).user.id, createdOwner.id);
  const self = await read(owner.user.id);
  const ownEmail = 'own-owner@example.test';
  const { user: assignedOwner } = await save(self, { signInEmail: ownEmail });
  assert.equal((await emailLogin(ownEmail)).user.id, assignedOwner.id);
  assert.equal((await login({ phone: self.phone })).user.id, assignedOwner.id);
  for (const action of ['request', 'confirm']) {
    await api('/auth/profile/email/' + action, {
      token: owner.accessToken, status: 404, json: { email: ownEmail, currentPassword: fixture.password },
    });
  }

  const { user: sameEmail } = await api('/users', { token: other.accessToken, status: 201, json: {
    role: 'trader', name: 'Other company staff', warehouseIds: [], initialPassword: fixture.password, signInEmail: staffEmail,
  } });
  assert.equal((await login({ email: staffEmail, tenantId: other.user.tenantId })).user.id, sameEmail.id);
  const recoveryEligible = address => pool.query(
    'SELECT * FROM auth_find_recovery_account(sha256($1::text::bytea), $2)', [address, tenantId],
  );
  assert.equal((await recoveryEligible(newEmail)).rowCount, 0);
  if (fixture.legacyOfficeEmails) {
    assert.equal((await recoveryEligible(fixture.legacyOfficeEmails.verified)).rowCount, 0);
  }
  mail.setAvailable(true);

  console.log('PASS owner-managed Office and Worker sign-in: email-only, phone-only, both, role changes, isolation, and no verification.');
}

module.exports = { checkManagedSignIn };
