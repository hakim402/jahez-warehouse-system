const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { approvalDetails } = require('./receipt-approval-fixture.cjs');

async function checkApprovalAccountability(api, fixture, hooks) {
  const { warehouse, unassigned, owner, ownerId, trader, traderId, worker, other, otherTrader,
    product, supplier, customer, image } = fixture;
  const dashboard = '/receipt-reviews/dashboard';
  const scope = '?warehouseId=' + warehouse;
  const reviews = '/warehouses/' + warehouse + '/receipt-reviews';
  const createOrder = async (warehouseId, token, brand) => {
    const order = await api('/orders', { token, status: 201, json: {
      warehouseId, supplierId: supplier, customerId: customer, lines: [{ productId: product, brand, cartons: 3, qtyPerCarton: 2 }],
    } });
    return api('/orders/' + order.id + '/confirm', { token, method: 'POST' });
  };
  const submit = (order, measured = true) => api('/receipts/confirm', { token: worker, json: {
    clientOperationId: randomUUID(), warehouseId: warehouse, orderId: order.id,
    lines: [{ orderLineId: order.lines[0].id, cartons: 3, unitsPerCarton: 2,
      ...(measured ? { lengthCm: 10, widthCm: 10, heightCm: 50, weightKg: 2 } : {}) }],
  } });
  const order = await createOrder(warehouse, trader, 'APPROVAL-PRICED');
  const receipt = await submit(order);
  const url = reviews + '/' + receipt.reviewId;
  const get = (token = owner) => api(url, { token });
  const post = (action, token, revision, fields = {}, status = 200) =>
    api(url + '/' + action, { token, status, json: { expectedRevision: revision, clientOperationId: randomUUID(), ...fields } });
  const task = async (filter = '') => (await api(dashboard + filter, { token: owner })).reviews.find(row => row.id === receipt.reviewId);
  assert.equal((await task('?unassigned=true')).nextActor.kind, 'owner');
  await api(dashboard, { token: trader, status: 403 });
  await api(dashboard, { token: worker, status: 403 });
  await api(dashboard + '?warehouseId=' + unassigned, { token: owner, status: 403 });
  assert.deepEqual((await api(dashboard, { token: other })).reviews, []);
  const elsewhereOrder = await createOrder(unassigned, otherTrader, 'OTHER-WAREHOUSE');
  const elsewhereReceipt = await api('/receipts/confirm', { token: otherTrader, json: {
    clientOperationId: randomUUID(), warehouseId: unassigned, orderId: elsewhereOrder.id,
    lines: [{ orderLineId: elsewhereOrder.lines[0].id, cartons: 3 }],
  } });
  const elsewhereReview = await api('/warehouses/' + unassigned + '/receipt-reviews', { token: otherTrader, json: {
    clientOperationId: randomUUID(), expectedRevision: 0, receiptId: elsewhereReceipt.id,
  } });
  const listed = await api(dashboard, { token: owner });
  assert.ok(listed.reviews.some(row => row.id === receipt.reviewId));
  assert.ok(listed.reviews.every(row => row.id !== elsewhereReview.id));
  await hooks.addWarehouse(ownerId, unassigned);
  const across = await api(dashboard, { token: owner });
  assert.ok(across.reviews.some(row => row.id === receipt.reviewId));
  assert.ok(across.reviews.some(row => row.id === elsewhereReview.id));
  assert.ok((await api(dashboard + '?warehouseId=' + unassigned, { token: owner })).reviews.every(row => row.warehouseId === unassigned));

  await post('approve', trader, 1, { approval: approvalDetails() }, 403);
  await post('reassign', owner, 1, { assigneeId: traderId });
  assert.equal((await task()).nextActor.userId, traderId);
  assert.equal(await task('?unassigned=true'), undefined);
  const discord = await post('return', trader, 2, { note: 'Please attach the supplier invoice.',
    requiredEvidence: ['supplier_invoice', 'receipt_photo'] });
  assert.equal(discord.status, 'returned');
  const issue = (await get()).issues[0];
  assert.deepEqual(issue.requiredEvidence, ['receipt_photo', 'supplier_invoice']);
  assert.equal((await task()).nextActor.kind, 'worker');
  const priced = approvalDetails({
    customerNotes: 'Customer-facing note approved by office.',
    pricing: { decision: 'priced', currency: 'USD', ratePerCbm: '19.99' },
  });
  await post('approve', trader, 3, { approval: priced }, 409);
  await post('reply', worker, 3, { issueId: issue.id, note: 'Internal response.' });
  await post('return', trader, 4, {
    issueId: issue.id, note: 'Please confirm the earlier response.', requiredEvidence: [],
  });
  await post('reply', worker, 5, { issueId: issue.id, note: 'Confirmed.' });
  assert.deepEqual((await get()).issues[0].requiredEvidence, ['receipt_photo', 'supplier_invoice']);
  await post('resolve', trader, 6, { issueId: issue.id, note: 'Internal office resolution.' });
  const missing = await post('approve', trader, 7, { approval: priced }, 409);
  assert.equal(missing.code, 'REQUIRED_RECEIPT_EVIDENCE');
  assert.deepEqual(missing.missingEvidence, [
    { issueId: issue.id, purpose: 'receipt_photo' }, { issueId: issue.id, purpose: 'supplier_invoice' },
  ]);
  await post('approve', trader, 7, {}, 400);
  await post('approve', trader, 7, { approval: { ...priced, whatsAppNumber: '2025550143' } }, 400);
  await post('approve', trader, 7, { approval: { ...priced, shippingMark: '' } }, 400);
  await post('approve', trader, 7, { approval: { ...priced, pricing: { ...priced.pricing, currency: 'ZZZ' } } }, 400);
  await post('approve', trader, 7, { approval: { ...priced, pricing: { ...priced.pricing, ratePerCbm: '1e2' } } }, 400);
  await post('approve', trader, 7, { approval: approvalDetails({ pricing: { decision: 'unpriced', ratePerCbm: '5' } }) }, 400);

  const upload = (purpose, entityType, entityId) => {
    const form = new FormData();
    for (const [field, value] of Object.entries({ uploadId: randomUUID(), purpose, entityType, entityId })) form.set(field, value);
    form.set('file', new Blob([image], { type: 'image/png' }), 'approval-evidence.png');
    return api('/files' + scope, { token: worker, form, status: 201 });
  };
  const evidence = await upload('supplier_invoice', 'receipt', receipt.id);
  const oneMissing = await post('approve', trader, 7, { approval: priced }, 409);
  assert.deepEqual(oneMissing.missingEvidence, [{ issueId: issue.id, purpose: 'receipt_photo' }]);
  await upload('receipt_photo', 'receipt_line', receipt.lines[0].id);

  await hooks.age(receipt.reviewId);
  await post('view', trader, 7);
  const overdue = await task('?overdue=true');
  assert.ok(overdue.overdue);
  assert.equal(overdue.lastAction.action, 'viewed');
  assert.ok(overdue.ageSeconds >= 0);
  await hooks.loseWarehouse(traderId, warehouse);
  const lost = await task('?unassigned=true&overdue=true');
  assert.deepEqual(lost.assignee, { id: traderId, name: 'trader', available: false });
  assert.equal(lost.nextActor.kind, 'owner');
  await post('approve', trader, 7, { approval: priced }, 403);
  await post('reassign', owner, 7, { assigneeId: traderId }, 400);
  const reassigned = await post('reassign', owner, 7, { assigneeId: ownerId });
  assert.equal((await task()).nextActor.userId, ownerId);
  await post('approve', owner, 7, { approval: priced }, 409);

  const command = { expectedRevision: reassigned.revision, clientOperationId: randomUUID(), approval: priced };
  const approve = (json, status = 200) => api(url + '/approve', { token: owner, json, status });
  const [accepted, retry] = await Promise.all([approve(command), approve(command)]);
  assert.deepEqual(retry, accepted);
  assert.deepEqual(await approve(command), accepted);
  await approve({ ...command, approval: { ...priced, customerName: 'Changed' } }, 409);
  await approve({ ...command, clientOperationId: randomUUID() }, 409);
  await hooks.verify(receipt.id, receipt.reviewId, fixture);
  await api(url + '/approval', { token: worker, status: 403 });
  await api(url + '/approval', { token: other, status: 403 });
  await api(url + '/approval', { token: trader, status: 403 });
  await api(url.replace(warehouse, unassigned) + '/approval', { token: owner, status: 404 });
  const snapshot = await api(url + '/approval', { token: owner });
  assert.equal(snapshot.receiptNo, receipt.receiptNo);
  assert.equal(snapshot.approvedAt, (await get()).approvedAt);
  assert.equal(snapshot.approvedBy, ownerId);
  assert.equal(snapshot.customerId, customer);
  assert.deepEqual(snapshot.totals, { cartons: 3, units: 6, cbm: '0.015000', weightKg: '2.000' });
  assert.deepEqual(snapshot.pricing, { decision: 'priced', currency: 'USD', ratePerCbm: '19.9900', totalCost: '0.30' });
  assert.equal(snapshot.customerNotes, priced.customerNotes);
  const privateValues = [priced.whatsAppNumber, priced.customerName, priced.customerNotes, '19.9900'];
  const publicProjections = await Promise.all([
    api(url, { token: worker }), api('/receipts/' + receipt.id, { token: worker }),
    api('/sync/pull' + scope, { token: worker }),
  ]);
  for (const value of privateValues) assert.ok(!JSON.stringify(publicProjections).includes(value));
  for (const value of ['Internal response.', 'Internal office resolution.', evidence.id]) assert.ok(!JSON.stringify(snapshot).includes(value));
  await api('/files/' + evidence.id + '/content', { token: owner, binary: true });
  assert.equal(await task(), undefined);
  assert.equal((await task('?status=approved')).nextActor, null);

  await hooks.addWarehouse(traderId, warehouse);
  const noCbm = await submit(await createOrder(warehouse, trader, 'APPROVAL-MEASURE'), false);
  const measureUrl = reviews + '/' + noCbm.reviewId + '/approve';
  const missingCbm = await api(measureUrl, { token: owner, status: 409,
    json: { expectedRevision: 1, clientOperationId: randomUUID(), approval: priced } });
  assert.equal(missingCbm.code, 'APPROVAL_CBM_REQUIRED');
  assert.equal((await api('/receipts/' + noCbm.id, { token: worker })).stockMovements.length, 0);
  await api(measureUrl, { token: owner, json: { expectedRevision: 1, clientOperationId: randomUUID(), approval: approvalDetails() } });
  const unpriced = await api(reviews + '/' + noCbm.reviewId + '/approval', { token: trader });
  assert.deepEqual(unpriced.pricing, { decision: 'unpriced', currency: null, ratePerCbm: null, totalCost: null });
}

module.exports = { checkApprovalAccountability };
