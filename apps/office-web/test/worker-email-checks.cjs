const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkWorkerEmail(api, fixture, pool, mail) {
  const login = phone => api('/auth/login', { status: 201,
    json: { phone, password: fixture.password, deviceId: randomUUID() } });
  const [owner, trader, worker, otherTenant] = await Promise.all(['0001', '0002', '0003', '0004'].map(login));
  const ownerToken = owner.accessToken;
  const emailLogin = (email, status, {
    tenantId = worker.user.tenantId, endpoint = '/auth/login/worker-email',
    deviceId = randomUUID(), password = fixture.password,
  } = {}) => api(endpoint, { status, json: { email, password, tenantId, deviceId } });
  const readUser = id => api('/users/' + id, { token: ownerToken });
  const updateUser = (id, version, changes, status = 200, token = ownerToken) => api('/users/' + id, {
    token, method: 'PATCH', status, json: { expectedVersion: version, ...changes },
  });
  const addWorker = (phone, email, status = 201) => api('/users', {
    token: ownerToken, status, json: { name: 'Synthetic email worker', phone, role: 'worker',
      initialPassword: fixture.password, warehouseIds: [fixture.warehouse], suggestedSignInEmail: email },
  });

  mail.setAvailable(false);
  if (fixture.legacyWorkerEmails) {
    const { suggested, verified, duplicate } = fixture.legacyWorkerEmails;
    assert.equal((await readUser(worker.user.id)).workerSignInEmail, suggested);
    assert.equal((await emailLogin(suggested, 201)).user.id, worker.user.id);
    assert.equal((await emailLogin(verified, 201)).user.id, (await login('0005')).user.id);
    await emailLogin(duplicate, 401);
    const duplicates = await pool.query('SELECT worker_sign_in_email FROM users WHERE suggested_sign_in_email = $1', [duplicate]);
    assert.deepEqual(duplicates.rows, [{ worker_sign_in_email: null }, { worker_sign_in_email: null }]);
  }

  const email = 'warehouse-worker@example.test';
  const original = await readUser(worker.user.id);
  const changes = { suggestedSignInEmail: email.toUpperCase() };
  await updateUser(worker.user.id, original.version, changes, 403, trader.accessToken);
  await updateUser(worker.user.id, original.version, changes, 404, otherTenant.accessToken);
  const assigned = (await updateUser(worker.user.id, original.version, changes)).user;
  assert.equal(assigned.workerSignInEmail, email);
  assert.equal(assigned.signInEmail, null);
  assert.equal(assigned.suggestedSignInEmail, null);
  assert.equal(mail.code(email), undefined);

  const deviceId = randomUUID();
  const signedIn = await emailLogin(email.toUpperCase(), 201, { deviceId });
  assert.deepEqual(signedIn.user, worker.user);
  const { rows: [session] } = await pool.query('SELECT device_id FROM auth_sessions WHERE id = $1', [signedIn.sessionId]);
  assert.equal(session.device_id, deviceId);
  await emailLogin(email, 401, { password: 'wrong-password' });
  await emailLogin(email, 401, { tenantId: otherTenant.user.tenantId });
  await emailLogin(email, 401, { endpoint: '/auth/login' });
  assert.deepEqual((await login('0003')).user, worker.user);
  await api('/auth/worker-email', { token: worker.accessToken, status: 404 });
  await api('/auth/profile/email/request', { token: worker.accessToken, status: 403,
    json: { email, currentPassword: fixture.password } });

  const duplicate = await addWorker('0039-duplicated', email, 409);
  assert.equal(duplicate.code, 'EMAIL_CONFLICT');
  const officeEmail = 'office-only@example.test';
  await pool.query('UPDATE users SET verified_sign_in_email = $1 WHERE id = $2', [officeEmail, owner.user.id]);
  assert.equal((await addWorker('0039-duplicated-office', officeEmail, 409)).code, 'EMAIL_CONFLICT');
  await emailLogin(officeEmail, 401);
  assert.equal((await emailLogin(officeEmail, 201, { endpoint: '/auth/login' })).user.id, owner.user.id);

  const createdEmail = 'new-worker@example.test';
  const created = (await addWorker('0039-new', createdEmail)).user;
  assert.equal(created.workerSignInEmail, createdEmail);
  assert.equal((await emailLogin(createdEmail, 201)).user.id, created.id);

  const editedEmail = 'corrected-worker@example.test';
  const edited = (await updateUser(worker.user.id, assigned.version, { suggestedSignInEmail: editedEmail })).user;
  await emailLogin(email, 401);
  assert.equal((await emailLogin(editedEmail, 201)).user.id, worker.user.id);
  const disabled = (await updateUser(worker.user.id, edited.version, { active: false })).user;
  await emailLogin(editedEmail, 401);
  const enabled = (await updateUser(worker.user.id, disabled.version, { active: true })).user;
  await emailLogin(editedEmail, 201);

  const promoted = (await updateUser(worker.user.id, enabled.version, { role: 'trader' })).user;
  assert.equal(promoted.suggestedSignInEmail, editedEmail);
  assert.equal(promoted.workerSignInEmail, null);
  await emailLogin(editedEmail, 401);
  await emailLogin(editedEmail, 401, { endpoint: '/auth/login' });
  const cleared = (await updateUser(created.id, created.version, { suggestedSignInEmail: null })).user;
  assert.equal(cleared.workerSignInEmail, null);
  await emailLogin(createdEmail, 401);
  await login('0039-new');

  mail.setAvailable(true);
  const request = (token, target) => api('/auth/profile/email/request', { token, status: 204,
    json: { email: target, currentPassword: fixture.password } });
  const confirm = (token, target, status) => api('/auth/profile/email/confirm', { token, status, json: { code: mail.code(target) } });
  const availableWorker = (await addWorker('0039-reserved', createdEmail)).user;
  assert.equal(availableWorker.workerSignInEmail, createdEmail);
  await request(trader.accessToken, createdEmail);
  await confirm(trader.accessToken, createdEmail, 409);
  const promotedSession = await login('0003');
  await request(promotedSession.accessToken, editedEmail);
  await confirm(promotedSession.accessToken, editedEmail, 204);
  await emailLogin(editedEmail, 201, { endpoint: '/auth/login' });

  console.log('PASS admin-assigned worker email, login without mail, password and device binding, account edits, duplicate rejection, and Office verification isolation.');
}

module.exports = { checkWorkerEmail };
