const assert = require('node:assert/strict');
const { randomUUID, randomBytes } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { approvalDetails } = require('../../server/test/receipt-approval-fixture.cjs');

async function checkDocumentEmail(api, fixture, pool, hooks) {
  const { warehouse, supplier, customer, product, password } = fixture;
  const [owner, trader, worker, other] = await Promise.all(['0001', '0002', '0003', '0004'].map(phone =>
    api('/auth/login', { status: 201, json: { phone, password } })));
  assert.equal((await pool.query('SELECT count(*)::int AS count FROM document_email_deliveries')).rows[0].count, 0);
  const token = owner.accessToken;
  const accountEmail = 'office-email-test@example.test';
  const phone = '+12025550181';
  const added = await api('/users', { token, status: 201, json: {
    name: 'Synthetic Office email account', role: 'trader', phone, initialPassword: password,
    warehouseIds: [warehouse], suggestedSignInEmail: accountEmail.toUpperCase(),
  } });
  assert.equal(added.user.suggestedSignInEmail, accountEmail);
  assert.equal(added.user.signInEmail, null);
  const login = (identity, status = 201) => api('/auth/login', {
    status, json: { ...identity, password, tenantId: owner.user.tenantId },
  });
  await login({ email: accountEmail }, 401);
  await api('/users', { token: trader.accessToken, status: 403 });
  const staff = await login({ phone });
  assert.equal((await api('/auth/profile', { token: staff.accessToken })).suggestedSignInEmail, accountEmail);
  await api('/auth/profile/email/request', { token: staff.accessToken, status: 204,
    json: { email: accountEmail, currentPassword: password } });
  await api('/auth/profile/email/confirm', { token: staff.accessToken, status: 204, json: { code: hooks.code(accountEmail) } });
  await login({ email: accountEmail });
  const verified = await api('/users/' + added.user.id, { token });
  assert.equal(verified.suggestedSignInEmail, null);
  assert.equal(verified.signInEmail, accountEmail);
  const edit = await api('/users/' + added.user.id, { token, method: 'PATCH',
    json: { expectedVersion: verified.version, suggestedSignInEmail: 'email-replacement@example.test' } });
  assert.equal(edit.user.signInEmail, accountEmail);
  await login({ email: 'email-replacement@example.test' }, 401);
  await login({ email: accountEmail });

  const root = '/warehouses/' + warehouse;
  const receiptPath = receipt => root + '/receipts/' + receipt.id + '/email';
  const order = await api('/orders', { status: 201, token, json: { warehouseId: warehouse, supplierId: supplier,
    customerId: customer, lines: [{ productId: product, cartons: 8, qtyPerCarton: 40, unitPrice: '2.50' }] } });
  await api('/orders/' + order.id + '/confirm', { method: 'POST', token });
  await pool.query("UPDATE warehouses SET receipt_review_enabled=true WHERE id=$1", [warehouse]);
  await pool.query("UPDATE parties SET email='supplier@example.test' WHERE id=$1", [supplier]);

  async function approve(address, whatsapp = '+12025550187') {
    const receipt = await api('/receipts/confirm', { token: worker.accessToken, json: {
      warehouseId: warehouse, orderId: order.id, clientOperationId: randomUUID(),
      lines: [{ orderLineId: order.lines[0].id, cartons: 1, unitsPerCarton: 40 }],
    } });
    const reviewPath = root + '/receipt-reviews/' + receipt.reviewId;
    const review = await api(reviewPath, { token });
    let revision = review.revision;
    for (const issue of review.issues) {
      revision = (await api(reviewPath + '/resolve', { token, json: {
        issueId: issue.id, expectedRevision: revision, clientOperationId: randomUUID(), note: 'Synthetic review',
      } })).revision;
    }
    const json = { expectedRevision: revision, clientOperationId: randomUUID(),
      approval: { ...approvalDetails({ whatsAppNumber: whatsapp }), customerEmail: address } };
    const replies = await Promise.all([api(reviewPath + '/approve', { token, json }), api(reviewPath + '/approve', { token, json })]);
    assert.deepEqual(replies[0], replies[1]);
    assert.ok(!JSON.stringify(replies[0]).includes('@example.test'));
    return receipt;
  }

  async function waitForJob(read) {
    for (let index = 0; index < 240; index += 1) {
      const job = await read();
      if (job.status === 'completed') return job;
      if (job.status === 'failed') throw new Error('Document job failed: ' + job.error);
      await delay(150);
    }
    throw new Error('Document job still pending');
  }
  const readReceipt = receipt => api(receiptPath(receipt), { token });
  const voucher = receipt => waitForJob(() => api('/exports/receipt-voucher/' + receipt.id + '?warehouseId=' + warehouse, { token }));
  const first = await approve('receipt@example.test', '');
  const held = await approve(null);
  assert.equal((await readReceipt(first)).reason, 'sending_disabled');
  assert.equal((await readReceipt(held)).reason, 'missing_email');
  await api(receiptPath(first), { token: worker.accessToken, status: 403 });
  await api(receiptPath(first), { token: other.accessToken, status: [403, 404] });
  await api(receiptPath(first), { token, json: { recipient: 'receipt@example.test' }, status: 503 });

  const file = await voucher(first);
  await voucher(held);
  hooks.enable();
  const automatic = await approve('automatic@example.test');
  const automaticFile = await voucher(automatic);
  await hooks.sweep();
  assert.equal((await readReceipt(automatic)).status, 'accepted');
  assert.deepEqual(hooks.sent.find(row => row.to === 'automatic@example.test').bytes,
    await api('/exports/' + automaticFile.id + '/file', { token, binary: true }));
  await api(receiptPath(first), { token, status: 200, json: { recipient: 'receipt@example.test' } });
  hooks.loseNext();
  await hooks.sweep();
  assert.equal((await readReceipt(first)).status, 'queued');
  await pool.query("UPDATE document_email_deliveries SET due_at=now() WHERE document_job_id=$1", [file.id]);
  await hooks.sweep();
  await hooks.sweep();
  assert.equal((await readReceipt(first)).status, 'accepted');
  const calls = hooks.sent.filter(row => row.to === 'receipt@example.test');
  assert.equal(calls.length, 2);
  assert.equal(calls[0].key, calls[1].key);
  assert.equal(calls[0].id, calls[1].id);
  assert.deepEqual(calls[1].bytes, await api('/exports/' + file.id + '/file', { token, binary: true }));
  await hooks.event('email.delivered', calls[0].id, true);
  assert.equal((await readReceipt(first)).status, 'accepted');
  await hooks.event('email.delivered', calls[0].id);
  await hooks.event('email.delivered', calls[0].id);
  await hooks.event('email.bounced', calls[0].id);
  assert.equal((await readReceipt(first)).status, 'delivered');
  await api(receiptPath(first), { token, status: 409, json: { recipient: 'receipt@example.test' } });
  await api(receiptPath(held), { token, status: 200, json: { recipient: 'corrected@example.test' } });
  await hooks.sweep();
  assert.equal((await readReceipt(held)).status, 'accepted');

  const ambiguous = await approve('ambiguous@example.test');
  const ambiguousFile = await voucher(ambiguous);
  hooks.loseNext();
  await hooks.sweep();
  await pool.query('UPDATE document_email_deliveries SET due_at=now() WHERE document_job_id=$1', [ambiguousFile.id]);
  hooks.rejectNext();
  await hooks.sweep();
  assert.equal((await readReceipt(ambiguous)).status, 'uncertain');
  await api(receiptPath(ambiguous), { token, status: 409, json: { recipient: 'ambiguous@example.test' } });

  const workbook = await api('/exports', { token, status: 201, json: {
    warehouseId: warehouse, kind: 'purchase_order', filters: { orderId: order.id },
  } });
  await waitForJob(() => api('/exports/' + workbook.id, { token }));
  const supplierPath = root + '/orders/' + order.id + '/workbooks/' + workbook.id + '/email';
  assert.equal((await api(supplierPath, { token })).status, 'not_requested');
  await api(supplierPath, { token, status: 409, json: { recipient: 'wrong@example.test' } });
  await Promise.all(Array.from({ length: 2 }, () => api(supplierPath, {
    token, status: 200, json: { recipient: 'supplier@example.test' },
  })));
  await hooks.sweep();
  const supplierMessages = hooks.sent.filter(row => row.to === 'supplier@example.test');
  assert.equal(supplierMessages.length, 1);
  assert.deepEqual(supplierMessages[0].bytes, await api('/exports/' + workbook.id + '/file', { token, binary: true }));
  console.log('PASS staff email staging and verification, Office phone/email login, automatic partial receipts, exact PDF, signed callbacks, lost-response idempotency, tenant and worker denial, and supplier workbook email.');
}

function simulatedEmail(secret, Webhook, origin) {
  const sent = [], providerIds = new Map();
  let enabled = false, lost = false, rejected = false;
  return {
    sent,
    enable: () => { enabled = true; },
    loseNext: () => { lost = true; },
    rejectNext: () => { rejected = true; },
    install(provider) {
      Object.defineProperty(provider, 'available', { get: () => enabled });
      provider.send = async (to, kind, fileName, bytes, key) => {
        if (rejected) { rejected = false; return { status: 'failed', reason: 'provider_rejected' }; }
        if (!providerIds.has(key)) providerIds.set(key, randomUUID());
        const id = providerIds.get(key);
        sent.push({ to, kind, fileName, bytes, key, id });
        if (lost) { lost = false; return { status: 'queued', reason: 'provider_response_unknown' }; }
        return { status: 'accepted', id };
      };
    },
    async event(type, id, invalid = false) {
      const body = JSON.stringify({ type, data: { email_id: id } });
      const message = 'msg_' + randomBytes(12).toString('hex');
      const now = new Date();
      const signature = new Webhook(secret).sign(message, now, body);
      const result = await fetch(origin + '/api/v1/webhooks/resend', { method: 'POST', body, headers: {
        'content-type': 'application/json', 'svix-id': message, 'svix-timestamp': String(Math.floor(now.getTime() / 1000)),
        'svix-signature': invalid ? 'v1,invalid' : signature,
      } });
      assert.equal(result.status, invalid ? 403 : 200);
    },
  };
}

module.exports = { checkDocumentEmail, simulatedEmail };
