const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { approvalDetails } = require('./receipt-approval-fixture.cjs');

async function checkCustomerDeliveries(api, fixture, pool, hooks) {
  const { warehouse, unassigned, customer, product, password } = fixture;
  const login = async phone => (await api('/auth/login', { json: { phone, password }, status: 201 })).accessToken;
  const [owner, worker, peer, other] = await Promise.all(['0001','0003','0005','0004'].map(login));
  const list = '/receipts/customers?warehouseId=';
  const rows = [randomUUID(), randomUUID()];
  const payload = {
    source: 'customer_delivery', clientOperationId: randomUUID(), warehouseId: warehouse,
    receivedAt: '2026-12-27T09:00:00Z', proposedCustomerName: 'Synthetic customer', shippingMark: 'TEST-22',
    lines: [
      { receiptLineId: rows[0], description: 'Small appliances', material: 'Steel', cartons: 20, cbmBasis: 'row_total', cbmValue: 3.32 },
      { receiptLineId: rows[1], description: 'Spare parts', cartons: 2, cbmBasis: 'row_total', cbmValue: 0.804 },
    ],
  };
  const submit = (json, status = 200) => api('/receipts/confirm', { json, token: worker, status });
  await api(list + unassigned, { token: worker, status: 403 });
  await api(list + warehouse, { token: other, status: 403 });
  await submit({ ...payload, warehouseId: unassigned }, 403);
  const receipt = await submit(payload);
  assert.equal(receipt.id, payload.clientOperationId);
  assert.equal(receipt.orderId, null);
  assert.equal(receipt.stockState, 'held');
  assert.deepEqual(receipt.stockMovements, []);
  assert.equal(receipt.lines.reduce((n, line) => n + line.cartons, 0), 22);
  assert.equal(receipt.lines.reduce((n, line) => n + line.cbm, 0), 4.124);
  const stock = async () => (await api('/stock?warehouseId=' + warehouse + '&customerId=' + customer, { token: worker })).balances;
  assert.deepEqual(await stock(), []);
  const replay = await api('/sync/push', { token: worker, status: 201, json: { operations: [payload] } });
  assert.deepEqual(replay.results[0].receipt, receipt);
  await submit({ ...payload, shippingMark: 'different' }, 409);
  const path = '/warehouses/' + warehouse + '/receipt-reviews/' + receipt.reviewId;
  const history = () => api(path, { token: owner });
  const review = await history();
  assert.equal(review.issues.length, 0);
  const notices = await pool.query("SELECT id FROM staff_notifications WHERE review_id=$1 AND kind='submitted'", [receipt.reviewId]);
  assert.equal(notices.rowCount, 1);
  const dashboard = await api('/receipt-reviews/dashboard?warehouseId=' + warehouse, { token: owner });
  assert.equal(dashboard.reviews.filter(r => r.receiptId === receipt.id).length, 1);
  for (const token of [peer, other]) {
    await api('/receipts/' + receipt.id, { token, status: 404 });
    await api('/receipts/' + receipt.id + '/evidence', { token, status: 404 });
  }
  let revision = 1;
  async function command(action, fields, token = owner, status = 200) {
    const result = await api(path + '/' + action, { token, status, json: { clientOperationId: randomUUID(), expectedRevision: revision, ...fields } });
    if (status === 200) revision = result.revision;
    return result;
  }
  const approval = approvalDetails({
    lineDetails: [{ receiptLineId: rows[0], description: 'Approved appliances', customerNote: 'Keep dry' },
      { receiptLineId: rows[1], customerNote: 'Handle upright' }],
    customerEmail: 'reviewed@example.test', pricing: { decision: 'priced', currency: 'USD', ratePerCbm: '10' } });
  assert.equal((await command('approve', { approval }, owner, 409)).code, 'CUSTOMER_REQUIRED');
  await command('confirm-customer', { customerId: customer }, worker, 403);
  await command('confirm-customer', { customerId: customer });
  assert.equal((await command('approve', { approval }, owner, 409)).code, 'GOODS_IDENTITY_REQUIRED');
  await command('return', { note: 'Verify the second row', receiptLineId: rows[1], requiredEvidence: ['piece_photo'] });
  const issueId = (await history()).issues[0].id;
  await command('reply', { issueId, note: 'Count verified', lines: [{ receiptLineId: rows[1], cartons: 2, modelNo: 'PART-2' }] }, worker);
  await command('resolve', { issueId, note: 'Accepted count' });
  const bytes = await require('../node_modules/sharp')({ create: { width: 8, height: 8, channels: 3, background: '#358' } }).png().toBuffer();
  const files = '/files?warehouseId=' + warehouse;
  function photo(id, purpose, target) {
    const form = new FormData();
    for (const [key, value] of Object.entries({ uploadId: id, purpose, entityType: 'receipt_line', entityId: target })) form.set(key, value);
    form.set('file', new Blob([bytes], { type: 'image/png' }), 'synthetic.png');
    return form;
  }
  const first = await api(files, { token: worker, status: 201, form: photo(randomUUID(), 'piece_photo', rows[0]) });
  await api(files, { token: peer, status: 404, form: photo(randomUUID(), 'piece_photo', rows[0]) });
  await api('/files/' + first.id + '/content', { token: peer, status: 404 });
  const id = randomUUID();
  for (const [purpose, row] of [['carton_label', rows[0]], ['customer_mark', rows[1]], ['receipt_photo', rows[1]]]) {
    const uploaded = await api(files, { token: worker, status: 201, form: photo(randomUUID(), purpose, row) });
    await api('/files/' + uploaded.id + '/content', { token: peer, status: 404 });
  }
  const deliveryPhoto = photo(randomUUID(), 'piece_photo', receipt.id);
  deliveryPhoto.set('entityType', 'receipt');
  await api(files, { token: worker, status: 201, form: deliveryPhoto });
  hooks.failNextStorageWrite();
  await api(files, { token: worker, status: 500, form: photo(id, 'piece_photo', rows[1]) });
  await api(files, { token: worker, status: 409, form: photo(id, 'piece_photo', rows[0]) });
  const manifest = () => api('/receipts/' + receipt.id + '/evidence', { token: worker });
  assert.equal((await manifest()).issues[0].required[0].fulfilled, false);
  assert.equal((await command('approve', { approval }, owner, 409)).code, 'REQUIRED_RECEIPT_EVIDENCE');
  const saved = await api(files, { token: worker, status: 201, form: photo(id, 'piece_photo', rows[1]) });
  assert.equal((await api(files, { token: worker, status: 201, form: photo(id, 'piece_photo', rows[1]) })).id, saved.id);
  await api(files, { token: worker, status: 409, form: photo(id, 'piece_photo', rows[0]) });
  assert.equal((await manifest()).issues[0].required[0].fulfilled, true);
  for (const receiptLineId of rows) await command('identify', { receiptLineId, productId: product, disposition: 'accepted', note: 'Catalog verified' });
  assert.deepEqual((await history()).actualRevisions[0], review.actualRevisions[0]);
  await command('approve', { approval, expectedRevision: 1 }, owner, 409);
  const confirm = { clientOperationId: randomUUID(), expectedRevision: revision, approval };
  const post = (body, status) => api(path + '/approve', { json: body, token: owner, status });
  const contenders = [confirm, { ...confirm, clientOperationId: randomUUID() }];
  const race = await Promise.all(contenders.map(body => post(body, [200,409])));
  assert.equal(race.filter(result => result.status === 'approved').length, 1);
  const winning = race.findIndex(result => result.status === 'approved');
  assert.deepEqual(await post(contenders[winning], 200), race[winning]);
  const snapshot = await api(path + '/approval', { token: owner });
  assert.equal(snapshot.totals.cbm, '4.124000');
  assert.equal(snapshot.pricing.totalCost, '41.24');
  assert.equal((await stock())[0].cartons, 22);
  assert.equal((await stock())[0].supplierId, null);
  assert.deepEqual(await hooks.whatsapp.counts(receipt.id), { intents: 0, approvals: 1, posts: 2 });
  assert.equal(await hooks.documents.jobCount(receipt.id, 'receipt_voucher'), 1);
  assert.equal((await pool.query('SELECT id FROM document_email_deliveries')).rowCount, 0);
  const dispatch = { clientOperationId: randomUUID(), warehouseId: warehouse, customerId: customer, lines: [{ productId: product, cartons: 22 }] };
  const ship = () => api('/dispatches', { token: worker, status: 201, json: dispatch });
  assert.deepEqual(await ship(), await ship());
  assert.equal((await stock())[0].cartons, 0);
  const known = await api(list + warehouse + '&q=sample', { token: worker });
  assert.deepEqual(known, [{ id: customer, name: 'Sample customer', shippingMark: null }]);
  const measured = await submit({ ...payload, proposedCustomerName: null, customerId: customer, clientOperationId: randomUUID(),
    lines: [{ receiptLineId: randomUUID(), description: 'Carton sample', cartons: 2, cbmBasis: 'per_carton_dimensions',
      lengthCm: 100, widthCm: 50, heightCm: 20, weightBasis: 'per_carton', weightValue: 3.5 },
      { receiptLineId: randomUUID(), description: 'Unmeasured sample', cartons: 1 }] });
  assert.equal(measured.lines.find(l => l.cartons === 2).cbm, 0.2);
  assert.equal(measured.lines.find(l => l.cartons === 2).weightKg, 7);
  assert.equal(measured.lines.find(l => l.cartons === 1).cbm, null);
  console.log('PASS customer delivery intake, exact row evidence, review, race, stock, dispatch and scoped lookup');
  return { receipt, measured, rows, owner, worker, approval, snapshot };
}
module.exports = { checkCustomerDeliveries };
