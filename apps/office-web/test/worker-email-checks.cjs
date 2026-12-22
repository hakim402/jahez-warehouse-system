const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkWorkerEmail(api, fixture, pool, mail) {
  const login = (phone, deviceId = randomUUID()) => api('/auth/login', { status: 201,
    json: { phone, password: fixture.password, deviceId } });
  const [owner, worker, otherSession, otherTenant] = await Promise.all(['0001', '0003', '0003', '0004'].map(phone => login(phone)));
  const path = '/auth/worker-email';
  const read = token => api(path, { token });
  const email = 'warehouse-worker@example.test';
  const initial = await api('/users/' + worker.user.id, { token: owner.accessToken });
  await api('/users/' + worker.user.id, { token: owner.accessToken, method: 'PATCH',
    json: { expectedVersion: initial.version, suggestedSignInEmail: email.toUpperCase() } });
  assert.deepEqual(await read(worker.accessToken), {
    signInEmail: null, suggestedSignInEmail: email, pendingEmail: null, emailAvailable: true,
  });
  const emailLogin = (status, { endpoint = '/auth/login/worker-email', tenantId = worker.user.tenantId, deviceId = randomUUID() } = {}) =>
    api(endpoint, { status, json: { email: email.toUpperCase(), password: fixture.password, tenantId, deviceId } });
  await emailLogin(401);
  await api(path, { token: owner.accessToken, status: 403 });
  await api('/auth/profile', { token: worker.accessToken, status: 403 });
  const request = (status, currentPassword = fixture.password, token = worker.accessToken, address = email) =>
    api(path + '/request', { token, json: { email: address, currentPassword }, status });
  await request(403, fixture.password, owner.accessToken);
  mail.setAvailable(false);
  assert.equal((await read(worker.accessToken)).emailAvailable, false);
  await request(503);
  assert.equal(mail.code(email), undefined);
  mail.setAvailable(true);
  await request(400, 'wrong-password');
  await request(204);
  assert.equal((await read(worker.accessToken)).pendingEmail, email);
  assert.equal((await read(otherSession.accessToken)).pendingEmail, null);
  await request(429);
  const code = mail.code(email);
  assert.ok(code);
  const confirm = (token, status, value = code) => api(path + '/confirm', { token, json: { code: value }, status });
  await confirm(otherSession.accessToken, 400);
  await confirm(otherTenant.accessToken, [400, 403]);
  await Promise.all([confirm(worker.accessToken, [204, 400]), confirm(worker.accessToken, [204, 400])]);
  assert.equal((await read(worker.accessToken)).signInEmail, email);
  await confirm(worker.accessToken, 400);
  const deviceId = randomUUID();
  const signedIn = await emailLogin(201, { deviceId });
  assert.deepEqual(signedIn.user, worker.user);
  const { rows: [session] } = await pool.query('SELECT device_id FROM auth_sessions WHERE id = $1', [signedIn.sessionId]);
  assert.equal(session.device_id, deviceId);
  await emailLogin(401, { endpoint: '/auth/login' });
  await emailLogin(401, { tenantId: otherTenant.user.tenantId });
  assert.deepEqual((await login('0003')).user, worker.user);
  await api('/auth/logout', { token: signedIn.accessToken, method: 'POST' });
  await api(path, { token: signedIn.accessToken, status: 401 });
  const readyOwnerEmail = 'office-only@example.test';
  await pool.query('UPDATE users SET verified_sign_in_email=$1 WHERE id=$2', [readyOwnerEmail, owner.user.id]);
  await api('/auth/login/worker-email', { status: 401, json: { email: readyOwnerEmail, password: fixture.password } });
  await api('/auth/login', { status: 201, json: { email: readyOwnerEmail, password: fixture.password } });
  console.log('PASS worker email verification, phone compatibility, installation identity, session and tenant isolation, disabled mail, and Office role isolation.');
}

module.exports = { checkWorkerEmail };
