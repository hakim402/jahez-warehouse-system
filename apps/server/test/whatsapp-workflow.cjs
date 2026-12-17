const assert = require('node:assert/strict');
const { createHmac, randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { approvalDetails } = require('./receipt-approval-fixture.cjs');

async function checkWhatsApp(api, fixture, hooks) {
  const { warehouse, unassigned, owner, trader, worker, other, otherTrader, supplier, customer, product } = fixture;
  const scope = '?warehouseId=' + warehouse;
  const root = '/warehouses/' + warehouse;
  const review = r => root + '/receipt-reviews/' + r.reviewId;
  const delivery = r => root + '/receipts/' + r.id + '/whatsapp';
  const status = r => api(delivery(r), { token: trader });
  const consent = (r, number, optedIn, token = owner, code = 200) =>
    api(review(r) + '/whatsapp-consent', { token, method: 'PUT', status: code,
      json: { number, optedIn, evidenceRef: 'synthetic-consent-record' } });
  const recover = (r, action, token = owner, code = 200) =>
    api(delivery(r) + '/recover', { token, status: code, json: { action, evidenceRef: 'synthetic-provider-ticket' } });
  const wait = async (read, ready, label) => {
    const deadline = Date.now() + 45_000;
    do {
      const value = await read();
      if (ready(value)) return value;
      await delay(150);
    } while (Date.now() < deadline);
    throw new Error(label + ' timed out');
  };
  const voucher = async (r, state = 'completed') => wait(
    () => api('/exports/receipt-voucher/' + r.id + scope, { token: trader }),
    job => job.status === state, 'voucher ' + state,
  );
  const state = (r, expected) => wait(() => status(r), row => row.status === expected, 'delivery ' + expected);
  const order = await api('/orders', { token: trader, status: 201, json: { warehouseId: warehouse, supplierId: supplier,
    customerId: customer, lines: [{ productId: product, size: 'WA-PARTIAL', cartons: 8, qtyPerCarton: 40,
      unitPrice: '2.50', lengthCm: 50, widthCm: 40, heightCm: 30, cbm: 0.48, weight: 16 }] } });
  await api('/orders/' + order.id + '/confirm', { token: trader, method: 'POST' });
  let seq = 0;
  const next = async () => {
    const number = '+120255501' + String(71 + seq++);
    const r = await api('/receipts/confirm', { token: worker, json: {
      warehouseId: warehouse, orderId: order.id, clientOperationId: randomUUID(),
      lines: [{ orderLineId: order.lines[0].id, cartons: 1, unitsPerCarton: 40, lengthCm: 50,
        widthCm: 40, heightCm: 30, weightKg: 2 }],
    } });
    await api(delivery(r), { token: trader, status: 404 });
    const current = await api(review(r), { token: owner });
    let revision = current.revision;
    for (const issue of current.issues) {
      const resolved = await api(review(r) + '/resolve', { token: owner, json: {
        issueId: issue.id, expectedRevision: revision, clientOperationId: randomUUID(), note: 'Synthetic resolution',
      } });
      revision = resolved.revision;
    }
    const json = { expectedRevision: revision, clientOperationId: randomUUID(), approval: approvalDetails({ whatsAppNumber: number }) };
    return { r, number, approve: (code = 200) => api(review(r) + '/approve', { token: owner, status: code, json }) };
  };
  const proofless = await next();
  await proofless.approve();
  assert.equal((await state(proofless.r, 'held')).reason, 'consent_missing');
  await consent(proofless.r, proofless.number, true);
  assert.equal((await status(proofless.r)).status, 'held');

  hooks.enable();
  const primary = await next();
  await consent(primary.r, primary.number, true, worker, 403);
  await consent(primary.r, primary.number, true, otherTrader, 404);
  assert.deepEqual(await consent(primary.r, primary.number, true), { consent: 'opted_in' });
  hooks.failApprovalIntent(primary.r.id);
  await primary.approve(500);
  assert.deepEqual(await hooks.counts(primary.r.id), { intents: 0, approvals: 0, posts: 0 });
  const approvals = await Promise.all([primary.approve(), primary.approve()]);
  assert.deepEqual(...approvals);
  assert.ok(!JSON.stringify(approvals).includes(primary.number));
  assert.deepEqual(await hooks.counts(primary.r.id), { intents: 1, approvals: 1, posts: 1 });
  const file = await voucher(primary.r);
  await hooks.sweep();
  const accepted = await state(primary.r, 'accepted');
  assert.ok(!JSON.stringify(accepted).includes(primary.number));
  const attempt = accepted.attempts[0];
  assert.equal(hooks.sends(primary.r.receiptNo).length, 1);
  assert.equal(hooks.sends(primary.r.receiptNo)[0].number, primary.number);
  assert.deepEqual(hooks.files.get('goods-receipt-' + primary.r.receiptNo + '.pdf'),
    await api('/exports/' + file.id + '/file', { token: trader, binary: true }));
  await api(delivery(primary.r), { status: 401 });
  await api(delivery(primary.r), { token: worker, status: 403 });
  await api(delivery(primary.r), { token: other, status: 404 });
  await api(delivery(primary.r), { token: otherTrader, status: 404 });
  await api(delivery(primary.r).replace(warehouse, unassigned), { token: otherTrader, status: 404 });
  await consent(primary.r, '+12025550199', true, owner, 409);
  await recover(primary.r, 'retry', owner, 409);
  await hooks.challenge();
  const callback = (update, options) => hooks.callback({
    id: attempt.providerMessageId, biz_opaque_callback_data: attempt.id, ...update,
  }, options);
  await callback({ status: 'failed', timestamp: '200' }, { invalid: true });
  await callback({ status: 'delivered', timestamp: '200' }, { wrongSender: true });
  assert.equal((await status(primary.r)).status, 'accepted');
  await callback({ status: 'delivered', timestamp: '200' });
  await callback({ status: 'delivered', timestamp: '200' });
  await callback({ status: 'sent', timestamp: '100', biz_opaque_callback_data: undefined });
  await callback({ status: 'failed', timestamp: '300', errors: [{ code: 131000 }] });
  assert.equal((await status(primary.r)).status, 'delivered');
  assert.equal(await hooks.callbacks(attempt.id), 3);

  const optedOut = await next();
  await consent(optedOut.r, optedOut.number, true);
  hooks.beforeUpload(optedOut.r.receiptNo, () => consent(optedOut.r, optedOut.number, false));
  await optedOut.approve();
  await voucher(optedOut.r);
  await hooks.process(optedOut.r.id);
  assert.equal((await state(optedOut.r, 'held')).reason, 'consent_withdrawn');
  assert.equal(hooks.sends(optedOut.r.receiptNo).length, 0);
  assert.deepEqual(await consent(optedOut.r, optedOut.number, true), { consent: 'consent_withdrawn' });
  await recover(optedOut.r, 'retry', owner, 409);

  const failedVoucher = await next();
  await consent(failedVoucher.r, failedVoucher.number, true);
  hooks.failVoucher(failedVoucher.r.id);
  await failedVoucher.approve();
  const failedJob = await voucher(failedVoucher.r, 'failed');
  assert.equal((await status(failedVoucher.r)).reason, 'voucher_failed');
  assert.deepEqual(await hooks.counts(failedVoucher.r.id), { intents: 1, approvals: 1, posts: 1 });
  await recover(failedVoucher.r, 'retry', owner, 409);
  const restarted = await api('/exports', { token: trader, status: 201,
    json: { warehouseId: warehouse, kind: 'receipt_voucher', filters: { receiptId: failedVoucher.r.id } } });
  assert.equal(restarted.id, failedJob.id);
  await voucher(failedVoucher.r);
  await hooks.process(failedVoucher.r.id);
  assert.equal(hooks.sends(failedVoucher.r.receiptNo).length, 0);
  await recover(failedVoucher.r, 'retry', otherTrader, 404);
  await recover(failedVoucher.r, 'retry');
  await hooks.process(failedVoucher.r.id);
  await state(failedVoucher.r, 'accepted');

  const ambiguous = await next();
  await consent(ambiguous.r, ambiguous.number, true);
  hooks.responses.set(ambiguous.r.receiptNo, [{ status: 'uncertain' }]);
  await ambiguous.approve();
  await voucher(ambiguous.r);
  await hooks.process(ambiguous.r.id);
  const uncertain = await state(ambiguous.r, 'uncertain');
  assert.equal(uncertain.attempts[0].providerMessageId, null);
  await recover(ambiguous.r, 'retry', owner, 409);
  await recover(ambiguous.r, 'reconcile_not_accepted', trader, 403);
  await hooks.process(ambiguous.r.id);
  assert.equal(hooks.sends(ambiguous.r.receiptNo).length, 1);
  const messageId = 'wamid.reconciled';
  await hooks.callback({ id: messageId, status: 'read', timestamp: '400',
    biz_opaque_callback_data: uncertain.attempts[0].id });
  assert.equal((await state(ambiguous.r, 'delivered')).attempts[0].providerMessageId, messageId);

  const rejected = await next();
  await consent(rejected.r, rejected.number, true);
  hooks.responses.set(rejected.r.receiptNo, [{ status: 'retry', code: 130429, delay: 60 }]);
  await rejected.approve();
  await voucher(rejected.r);
  await hooks.process(rejected.r.id);
  await wait(() => status(rejected.r), row => row.status === 'queued' && row.attempts[0]?.errorCode === 130429, 'scheduled retry');
  await hooks.process(rejected.r.id);
  assert.equal(hooks.sends(rejected.r.receiptNo).length, 1);
  await hooks.dueNow(rejected.r.id);
  await Promise.all([hooks.process(rejected.r.id), hooks.process(rejected.r.id)]);
  assert.equal((await state(rejected.r, 'accepted')).attempts.length, 2);
  assert.equal(hooks.sends(rejected.r.receiptNo).length, 2);
  const acceptedRetry = (await status(rejected.r)).attempts[0];
  const retryCallback = { id: acceptedRetry.providerMessageId, biz_opaque_callback_data: acceptedRetry.id };
  await hooks.callback({ ...retryCallback, status: 'failed', timestamp: '600', errors: [{ code: 131056 }] });
  await hooks.callback({ ...retryCallback, status: 'sent', timestamp: '500' });
  assert.equal((await status(rejected.r)).status, 'queued');
  await hooks.dueNow(rejected.r.id);
  await hooks.process(rejected.r.id);
  assert.equal((await state(rejected.r, 'accepted')).attempts.length, 3);
  assert.equal(hooks.sends(rejected.r.receiptNo).length, 3);

  const manual = await next();
  await consent(manual.r, manual.number, true);
  hooks.responses.set(manual.r.receiptNo, [{ status: 'uncertain' }]);
  await manual.approve();
  await voucher(manual.r);
  await hooks.process(manual.r.id);
  await state(manual.r, 'uncertain');
  assert.equal((await recover(manual.r, 'reconcile_not_accepted')).reason, 'confirmed_not_accepted');
  await recover(manual.r, 'retry');
  await hooks.process(manual.r.id);
  await state(manual.r, 'accepted');
  assert.equal(hooks.sends(manual.r.receiptNo).length, 2);
  assert.equal((await api('/orders/' + order.id, { token: trader })).status, 'partly_received');
}

module.exports = { checkWhatsApp };
