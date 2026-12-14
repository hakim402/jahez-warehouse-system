const { approvalDetails } = require('./receipt-approval-fixture.cjs');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkReceivingDiscrepancies(api, fixture, failNextStorageWrite) {
  const { warehouse, unassigned, owner, trader, traderId, worker, other, otherWorker, otherTrader, product, supplier, customer, image } = fixture;
  const scope = '?warehouseId=' + warehouse;
  const receipts = '/warehouses/' + warehouse + '/receipt-reviews';
  const brand = 'DISCREPANCY-400';
  const orderLine = { productId: product, brand, cartons: 10, qtyPerCarton: 40,
    lengthCm: 50, widthCm: 40, heightCm: 30, weight: 20, cbm: 0.6 };

  async function order(line) {
    const created = await api('/orders', { token: trader, status: 201, json: {
      warehouseId: warehouse, supplierId: supplier, customerId: customer, lines: [line],
    } });
    return api('/orders/' + created.id + '/confirm', { token: trader, method: 'POST' });
  }
  const planned = await order(orderLine);
  const observed = {
    orderLineId: planned.lines[0].id, cartons: 16, unitsPerCarton: 25, totalUnits: 400,
    modelNo: 'OBSERVED-25', lengthCm: 40, widthCm: 50, heightCm: 30, weightKg: 35,
    condition: 'damaged', observation: 'Different packing and a crushed carton.',
  };
  const payload = { warehouseId: warehouse, orderId: planned.id, clientOperationId: randomUUID(),
    receivedAt: '2026-12-04T06:00:00.000Z', workerNote: 'Supplier count needs review.', lines: [observed] };
  const confirm = (json, status = 200) => api('/receipts/confirm', { token: worker, json, status });
  await confirm({ ...payload, clientOperationId: randomUUID(), lines: [{ ...observed, totalUnits: 401 }] }, 400);
  const synced = await api('/sync/push', { token: worker, status: 201, json: { operations: [payload] } });
  const held = synced.results[0].receipt;
  assert.equal(held.stockState, 'held');
  assert.deepEqual(await confirm(payload), held);
  const url = receipts + '/' + held.reviewId;
  const review = (token = trader) => api(url, { token });
  const change = (action, token, revision, fields = {}, status = 200) =>
    api(url + '/' + action, { token, status, json: { clientOperationId: randomUUID(), expectedRevision: revision,
      ...(action === 'approve' ? { approval: approvalDetails() } : {}), ...fields } });

  const initial = await review();
  const expected = initial.expectedLines[0];
  const actual = initial.actualRevisions[0].lines[0];
  assert.deepEqual([expected.cartons, expected.unitsPerCarton, expected.totalUnits], [10, 40, 400]);
  assert.deepEqual([actual.cartons, actual.unitsPerCarton, actual.totalUnits], [16, 25, 400]);
  assert.equal(actual.totalUnitsObserved, true);
  assert.deepEqual([expected.lengthCm, expected.widthCm, expected.heightCm], [50, 40, 30]);
  assert.deepEqual([actual.lengthCm, actual.widthCm, actual.heightCm], [40, 50, 30]);
  assert.equal(actual.observation, observed.observation);
  const byKind = (kind) => initial.issues.find(issue => issue.kind === kind);
  assert.deepEqual([byKind('extra').expected, byKind('extra').actual], [10, 16]);
  const packing = byKind('packing');
  assert.deepEqual([packing.expected, packing.actual], [40, 25]);
  assert.deepEqual([byKind('model').expectedText, byKind('model').actualText], ['ORDERED-40', 'OBSERVED-25']);
  for (const kind of ['length', 'width', 'weight', 'damaged']) assert.ok(byKind(kind));
  assert.equal(byKind('units'), undefined);
  assert.deepEqual(initial.issues.filter(issue => issue.kind === 'worker_concern').map(issue => issue.workerNote).sort(),
    [payload.workerNote, observed.observation].sort());
  assert.deepEqual((await api('/stock' + scope + '&brand=' + brand, { token: trader })).balances, []);
  const blocked = await api('/findings/' + packing.id, { token: trader, method: 'PATCH', status: 409,
    json: { status: 'resolved', note: 'Legacy shortcut' } });
  assert.equal(blocked.code, 'RECEIPT_REVIEW_REQUIRED');
  await change('approve', owner, 1, {}, 409);
  const peerReceipt = await api('/receipts/' + held.id, { token: otherWorker });
  assert.equal(peerReceipt.workerNote, undefined);
  assert.equal(peerReceipt.lines[0].observation, undefined);
  assert.ok(peerReceipt.findings.every(finding => finding.type !== 'worker_concern'));

  const uploadId = randomUUID();
  const form = (purpose, id, receiptId = held.id) => {
    const body = new FormData();
    body.set('uploadId', id);
    body.set('purpose', purpose);
    body.set('entityType', 'receipt');
    body.set('entityId', receiptId);
    body.set('file', new Blob([image], { type: 'image/png' }), 'synthetic-supplier.png');
    return body;
  };
  const upload = (purpose, id, token = worker, status = 201, receiptId = held.id) =>
    api('/files' + scope, { token, status, form: form(purpose, id, receiptId) });
  await upload('supplier_invoice', randomUUID(), otherWorker, 404);
  await upload('supplier_invoice', randomUUID(), other, 403);
  failNextStorageWrite();
  await upload('supplier_invoice', uploadId, worker, 500);
  const [invoice, replay] = await Promise.all([upload('supplier_invoice', uploadId), upload('supplier_invoice', uploadId)]);
  assert.deepEqual(replay, invoice);
  assert.equal(invoice.originalName, undefined);
  await upload('supplier_receipt', uploadId, worker, 409);
  const supplierReceipt = await upload('supplier_receipt', randomUUID());
  const documents = '/files' + scope + '&entityType=receipt&entityId=' + held.id;
  assert.deepEqual((await api(documents, { token: worker })).files, []);
  assert.deepEqual((await api(documents, { token: trader })).files.map(file => file.id).sort(),
    [invoice.id, supplierReceipt.id].sort());
  await api('/files/' + invoice.id + '/content', { token: worker, status: 403 });
  await api('/files/' + invoice.id + '/content', { token: otherWorker, status: 404 });
  await api('/files/' + invoice.id + '/content', { token: other, status: 404 });
  await api('/files/' + invoice.id + '/content', { token: otherTrader, status: 404 });
  assert.deepEqual(await api('/files/' + invoice.id + '/content', { token: trader, binary: true }), image);

  await change('reassign', owner, 1, { assigneeId: traderId });
  await change('view', trader, 2, { issueId: packing.id });
  await change('view', trader, 2, { issueId: packing.id });
  const acknowledged = await review();
  assert.ok(acknowledged.issues.find(issue => issue.id === packing.id).viewedAt);
  assert.equal(acknowledged.issues.find(issue => issue.id === packing.id).status, 'new');
  const workerHistory = (await review(worker)).history;
  assert.deepEqual(workerHistory.filter(row => row.issueId === packing.id && row.action === 'viewed')
    .map(row => row.actorId), [traderId]);
  await change('return', trader, 2, { issueId: packing.id, note: 'Please recount the packing and inspect the damage.' });
  const reply = { expectedRevision: 3, clientOperationId: randomUUID(), issueId: packing.id,
    note: 'Recounted the cartons. Quantity and packing are correct.',
    lines: [{ receiptLineId: held.lines[0].id, weightKg: 32, observation: 'Two cartons have damaged corners.' }] };
  const resubmit = () => api(url + '/reply', { token: worker, json: reply });
  const replies = await Promise.all([resubmit(), resubmit()]);
  assert.deepEqual(replies[0], replies[1]);
  assert.equal(replies[0].revision, 4);
  const corrected = await review();
  assert.equal(corrected.actualRevisions.length, 2);
  assert.equal(corrected.actualRevisions[0].lines[0].weightKg, 35);
  assert.equal(corrected.actualRevisions[1].lines[0].weightKg, 32);
  assert.equal(corrected.history.find(row => row.action === 'replied').assigneeId, traderId);
  assert.equal(corrected.issues.find(issue => issue.workerNote === 'Two cartons have damaged corners.').createdRevision, 4);
  await change('approve', trader, 3, {}, 409);
  await change('approve', trader, 4, {}, 409);
  assert.deepEqual((await api(documents, { token: trader })).files.map(file => file.id).sort(), [invoice.id, supplierReceipt.id].sort());
  let revision = 4;
  for (const issue of corrected.issues) {
    const resolution = await change('resolve', trader, revision, { issueId: issue.id, note: 'Reviewed and accepted the documented difference.' });
    revision = resolution.revision;
  }
  await change('approve', trader, revision);
  const released = await api('/receipts/' + held.id, { token: worker });
  assert.deepEqual(released.stockMovements.map(move => [move.cartons, move.qty]), [[16, 400]]);
  assert.equal((await api('/orders/' + planned.id, { token: trader })).status, 'received');

  const dispatched = await api('/dispatches', { token: worker, status: 201, json: {
    warehouseId: warehouse, customerId: customer, clientOperationId: randomUUID(),
    lines: [{ supplierId: supplier, productId: product, brand, cartons: 1 }],
  } });
  const shipment = '/files' + scope + '&dispatchId=' + dispatched.id;
  assert.deepEqual((await api(shipment, { token: trader })).files.map(file => file.id).sort(), [invoice.id, supplierReceipt.id].sort());
  await api(shipment, { token: worker, status: 403 });
  await api(shipment.replace(warehouse, unassigned), { token: otherTrader, status: 404 });

  const split = await order({ productId: product, brand: 'SPLIT-PACK', cartons: 10, qtyPerCarton: 40 });
  const splitReceipt = await confirm({ warehouseId: warehouse, orderId: split.id, clientOperationId: randomUUID(),
    lines: [30, 50].map(unitsPerCarton => ({ orderLineId: split.lines[0].id, cartons: 5, unitsPerCarton })) });
  const splitPath = receipts + '/' + splitReceipt.reviewId;
  const splitReview = await api(splitPath, { token: trader });
  assert.deepEqual(splitReview.actualRevisions[0].lines.map(line => line.totalUnits).sort(), [150, 250]);
  assert.deepEqual(splitReview.issues.map(issue => issue.kind), ['packing', 'packing']);
  assert.ok(splitReview.comparisonGaps.every(gap => gap.missingExpected.includes('lengthCm') && gap.missingObserved.includes('modelNo')));
  for (const [index, issue] of splitReview.issues.entries()) {
    await api(splitPath + '/resolve', { token: owner, json: {
      expectedRevision: index + 1, clientOperationId: randomUUID(), issueId: issue.id, note: 'Accepted the split pack.',
    } });
  }
  await api(splitPath + '/approve', { token: owner, json: { expectedRevision: 3, clientOperationId: randomUUID(), approval: approvalDetails() } });
  assert.deepEqual((await api('/receipts/' + splitReceipt.id, { token: worker })).stockMovements
    .map(move => [move.cartons, move.qty]).sort(), [[5, 150], [5, 250]]);

  const counted = await order({ productId: product, brand: 'COUNTED-UNITS', cartons: 10, qtyPerCarton: 40 });
  const countedReceipt = await confirm({ warehouseId: warehouse, orderId: counted.id, clientOperationId: randomUUID(),
    lines: [{ orderLineId: counted.lines[0].id, cartons: 16, totalUnits: 400 }] });
  const countedPath = receipts + '/' + countedReceipt.reviewId;
  const cartonIssue = (await api(countedPath, { token: owner })).issues.find(issue => issue.kind === 'extra');
  await api(countedPath + '/return', { token: owner, json: {
    clientOperationId: randomUUID(), expectedRevision: 1, issueId: cartonIssue.id, note: 'Recount the cartons.',
  } });
  await api(countedPath + '/reply', { token: worker, json: {
    clientOperationId: randomUUID(), expectedRevision: 2, issueId: cartonIssue.id, note: 'Verified 15 cartons.',
    lines: [{ receiptLineId: countedReceipt.lines[0].id, cartons: 15 }],
  } });
  const recounted = (await api(countedPath, { token: owner })).actualRevisions.at(-1).lines[0];
  assert.deepEqual([recounted.cartons, recounted.unitsPerCarton, recounted.totalUnits, recounted.totalUnitsObserved],
    [15, null, 400, true]);

  const goodsPhoto = await upload('receipt_photo', randomUUID());
  return { receiptNo: held.receiptNo, goodsPhotoId: goodsPhoto.id };

}

module.exports = { checkReceivingDiscrepancies };
