const { approvalDetails } = require('./receipt-approval-fixture.cjs');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');

async function checkHeldReceiving(api, fixture, socket, checkLedger, workbook) {
  const { warehouse, supplier, customer, product, owner, trader, worker, otherWorker, workerId } = fixture;
  const scope = '?warehouseId=' + warehouse;
  const reviews = '/warehouses/' + warehouse + '/receipt-reviews';
  const orderPath = (id) => '/orders/' + id;
  const createOrder = async (brand) => {
    const order = await api('/orders', { token: trader, status: 201, json: {
      warehouseId: warehouse, supplierId: supplier, customerId: customer,
      lines: [{ productId: product, brand, cartons: 10, qtyPerCarton: 40 }],
    } });
    return api(orderPath(order.id) + '/confirm', { token: trader, method: 'POST' });
  };
  const receivePayload = (order, cartons, receivedAt) => ({
    clientOperationId: randomUUID(), warehouseId: warehouse, orderId: order.id, receivedAt,
    lines: [{ orderLineId: order.lines[0].id, cartons, lengthCm: 50, widthCm: 40, heightCm: 30 }],
  });
  const confirm = (payload, status = 200, token = worker) => api('/receipts/confirm', { token, json: payload, status });
  const sync = async (payload) => (await api('/sync/push', { token: worker, status: 201, json: { operations: [payload] } })).results[0];
  const stock = (brand) => api('/stock' + scope + '&brand=' + encodeURIComponent(brand), { token: worker });
  const age = (brand) => api('/stock/age' + scope + '&brand=' + encodeURIComponent(brand), { token: worker });
  const detail = (id, token = owner) => api(reviews + '/' + id, { token });
  const command = (receipt, action, token, revision, fields = {}, status = 200) =>
    api(reviews + '/' + receipt.reviewId + '/' + action, { token, status, json: {
      expectedRevision: revision, clientOperationId: randomUUID(), ...(action === 'approve' ? { approval: approvalDetails() } : {}), ...fields,
    } });
  const dispatch = (brand, cartons, status = 201, clientOperationId = randomUUID()) =>
    api('/dispatches', { token: worker, status, json: {
      warehouseId: warehouse, customerId: customer, clientOperationId,
      lines: [{ supplierId: supplier, productId: product, brand, cartons }],
    } });
  const event = (name, id) => {
    let listener;
    const received = new Promise(resolve => {
      listener = payload => { if (!id || payload.id === id) resolve(payload); };
      socket.on(name, listener);
    });
    return Promise.race([received, delay(5_000).then(() => null)])
      .finally(() => socket.off(name, listener));
  };

  const firstOrder = await createOrder('HELD-PACKING');
  const arrival = '2026-12-01T05:06:07.000Z';
  const reportDate = arrival.slice(0, 10);
  const firstPayload = receivePayload(firstOrder, 10, arrival);
  const submitted = event('receipt.submitted');
  const [{ receipt: held }, onlineReplay] = await Promise.all([sync(firstPayload), confirm(firstPayload)]);
  assert.deepEqual(held, onlineReplay);
  assert.equal((await submitted)?.id, held.id);
  assert.equal(held.stockState, 'held');
  assert.equal(held.receivedBy, workerId);
  assert.equal(held.receivedAt, arrival);
  assert.deepEqual(held.stockMovements, []);
  assert.deepEqual((await stock('HELD-PACKING')).balances, []);
  assert.deepEqual((await age('HELD-PACKING')).age, []);
  await dispatch('HELD-PACKING', 1, 409);

  const photo = new FormData();
  photo.set('uploadId', randomUUID());
  photo.set('purpose', 'adjustment_photo');
  photo.set('file', new Blob([fixture.image], { type: 'image/png' }), 'adjustment.png');
  const { id: photoFileId } = await api('/files' + scope, { token: trader, form: photo, status: 201 });
  const adjustment = { warehouseId: warehouse, clientOperationId: randomUUID(), photoFileId,
    reason: 'Synthetic stock correction', cartons: -1 };
  await api('/stock/adjustments', { token: trader, status: 404, json: { ...adjustment, receiptLineId: held.lines[0].id } });
  await api('/stock/adjustments', { token: trader, status: 409, json: {
    ...adjustment, supplierId: supplier, customerId: customer, productId: product, brand: 'HELD-PACKING',
  } });

  await command(held, 'approve', worker, 1, {}, 403);
  await api(reviews + '/' + held.reviewId, { token: otherWorker, status: 404 });
  const peerQueue = (await api('/orders/awaiting' + scope, { token: otherWorker })).find(order => order.id === firstOrder.id);
  assert.deepEqual([peerQueue.orderedUnits, peerQueue.pendingUnits, peerQueue.approvedUnits, peerQueue.remainingUnits], [400, 400, 0, 0]);
  assert.equal(peerQueue.pendingCartons, 10);
  await api(orderPath(firstOrder.id) + '/cancel', { token: owner, method: 'POST', status: 400 });
  await confirm(receivePayload(firstOrder, 1, arrival), 409);
  assert.equal((await detail(held.reviewId, worker)).history.length, 1);
  await command(held, 'return', owner, 1, { note: 'Verify the packing on the cartons.' });
  const [{ id: issueId }] = (await detail(held.reviewId)).issues;
  await command(held, 'approve', owner, 1, {}, 409);
  await command(held, 'approve', owner, 2, {}, 409);
  const reply = await command(held, 'reply', worker, 2, {
    issueId, note: 'Counted 16 cartons with 25 units in each.',
    lines: [{ receiptLineId: held.lines[0].id, cartons: 16, unitsPerCarton: 25, weightKg: 32 }],
  });
  assert.equal(reply.revision, 3);
  const corrected = (await api(orderPath(firstOrder.id), { token: trader })).lines[0];
  assert.deepEqual([corrected.pendingCartons, corrected.pendingUnits, corrected.approvedUnits], [16, 400, 0]);
  const reports = () => Promise.all([
    workbook('goods_received', { from: reportDate, to: reportDate }),
    workbook('order_vs_received', { orderId: firstOrder.id }),
  ]);
  const [heldSheet, heldComparison] = await reports();
  assert.equal(heldSheet.getCell('A2').value, held.receiptNo);
  assert.deepEqual(['H2', 'I2', 'N2', 'O2', 'P2', 'Q2', 'R2'].map(cell => heldSheet.getCell(cell).value),
    [null, null, 'Held', 16, 400, 0.96, 32]);
  assert.deepEqual(['H3', 'I3', 'O3', 'P3'].map(cell => heldSheet.getCell(cell).value), [0, 0, 16, 400]);
  assert.deepEqual(['H2', 'I2', 'K2', 'O2', 'P2', 'Q2'].map(cell => heldComparison.getCell(cell).value),
    [0, 0, 'pending', 16, 400, 0.96]);
  let revision = 3;
  for (const issue of (await detail(held.reviewId)).issues) {
    const resolved = await command(held, 'resolve', owner, revision, { issueId: issue.id, note: 'Accepted the corrected packing.' });
    revision = resolved.revision;
  }
  const approval = { expectedRevision: revision, clientOperationId: randomUUID(), approval: approvalDetails() };
  const approve = () => api(reviews + '/' + held.reviewId + '/approve', { token: owner, json: approval });
  const releasedEvent = event('receipt.confirmed', held.id);
  const dispatchOperation = randomUUID();
  const [approved, approvalReplay, racedDispatch] = await Promise.all([
    approve(), approve(), dispatch('HELD-PACKING', 1, [201, 409], dispatchOperation),
  ]);
  assert.deepEqual(approved, approvalReplay);
  assert.equal((await releasedEvent)?.stockState, 'released');
  assert.equal((await detail(held.reviewId)).history.filter(row => row.action === 'approved').length, 1);
  await command(held, 'approve', owner, revision, {}, 409);
  const released = await api('/receipts/' + held.id, { token: worker });
  assert.equal(released.status, 'confirmed');
  assert.equal(released.receivedAt, arrival);
  assert.equal(released.approvedActualRevision, 3);
  assert.equal(released.stockMovements.length, 1);
  assert.deepEqual([released.stockMovements[0].cartons, released.stockMovements[0].qty, released.stockMovements[0].cbm],
    [16, 400, 0.96]);
  assert.deepEqual(await confirm(firstPayload), held);
  assert.deepEqual((await sync(firstPayload)).receipt, held);
  await checkLedger(held, workerId);
  const shipment = racedDispatch.id ? racedDispatch : await dispatch('HELD-PACKING', 1, 201, dispatchOperation);
  assert.equal(shipment.lines[0].allocations[0].receivedAt, arrival);
  assert.equal(shipment.lines[0].weightKg, 2);
  assert.equal((await stock('HELD-PACKING')).balances[0].cartons, 15);
  assert.equal((await age('HELD-PACKING')).age[0].receivedAt, arrival);
  assert.ok((await age('HELD-PACKING')).age[0].daysInStorage > 0);
  const packingAge = (await age('HELD-PACKING')).age[0];
  assert.deepEqual([packingAge.receiptNo, packingAge.cartons, packingAge.qty], [held.receiptNo, 15, 375]);
  assert.ok(packingAge.product && Object.keys(packingAge.product).every(key =>
    ['nameAr', 'nameEn', 'nameCn', 'modelNo', 'photoUrl'].includes(key)));
  for (const key of ['price', 'cost', 'unitPrice', 'totalCost', 'ratePerCbm']) assert.equal(key in packingAge, false);
  const received = await api(orderPath(firstOrder.id), { token: trader });
  assert.equal(received.status, 'received');
  assert.deepEqual([received.lines[0].pendingCartons, received.lines[0].approvedCartons, received.lines[0].approvedUnits], [0, 16, 400]);
  const [releasedSheet, approvedComparison] = await reports();
  assert.deepEqual(['H2', 'I2', 'J2', 'K2', 'N2', 'O2', 'P2'].map(cell => releasedSheet.getCell(cell).value),
    [16, 400, 0.96, 32, 'Released', null, null]);
  assert.deepEqual(['H3', 'I3', 'O3', 'P3'].map(cell => releasedSheet.getCell(cell).value), [16, 400, 0, 0]);
  assert.deepEqual(['H2', 'I2', 'J2', 'K2', 'M2', 'O2', 'P2'].map(cell => approvedComparison.getCell(cell).value),
    [16, 400, 6, 'complete', 0.96, 0, 0]);

  const partialOrder = await createOrder('HELD-PARTIAL');
  const newerArrival = '2026-12-03T12:00:00.000Z';
  const oldestArrival = '2026-12-02T12:00:00.000Z';
  const submissions = await Promise.all([
    confirm(receivePayload(partialOrder, 6, newerArrival), [200, 409]),
    confirm(receivePayload(partialOrder, 6, newerArrival), [200, 409], otherWorker),
  ]);
  const first = submissions.find(item => item.reviewId);
  assert.equal(submissions.filter(item => item.code === 'ORDER_BALANCE_RESERVED').length, 1);
  assert.ok(first);
  const reviewOfFirst = await detail(first.reviewId);
  const issue = reviewOfFirst.issues.find(item => item.kind === 'missing');
  const documented = await command(first, 'resolve', owner, 1, { issueId: issue.id, note: 'Partial delivery. Four cartons are due later.' });
  await command(first, 'approve', owner, documented.revision);
  const partial = await api(orderPath(partialOrder.id), { token: trader });
  assert.equal(partial.status, 'partly_received');
  assert.deepEqual([partial.lines[0].approvedUnits, partial.lines[0].remainingUnits], [240, 160]);
  const second = await confirm(receivePayload(partialOrder, 4, oldestArrival));
  const partialComparison = await workbook('order_vs_received', { orderId: partialOrder.id });
  assert.deepEqual(['H2', 'I2', 'K2', 'O2', 'P2'].map(cell => partialComparison.getCell(cell).value),
    [6, 240, 'partial', 4, 160]);
  assert.equal((await stock('HELD-PARTIAL')).balances[0].cartons, 6);
  await command(second, 'approve', owner, 1);
  const partialSnapshots = await Promise.all([first, second].map(delivery =>
    api(reviews + '/' + delivery.reviewId + '/approval', { token: owner })));
  assert.deepEqual(partialSnapshots.map(snapshot => [snapshot.receiptNo, snapshot.totals.cartons, snapshot.totals.units]),
    [[first.receiptNo, 6, 240], [second.receiptNo, 4, 160]]);
  assert.ok(partialSnapshots.every(snapshot => snapshot.pricing.ratePerCbm === null && snapshot.pricing.totalCost === null));
  assert.equal((await api(orderPath(partialOrder.id), { token: trader })).status, 'received');
  const orderedAge = (await age('HELD-PARTIAL')).age;
  assert.deepEqual(orderedAge.map(row => [row.receiptId, row.receivedAt]),
    [[second.id, oldestArrival], [first.id, newerArrival]]);
  const concurrent = await Promise.all([
    dispatch('HELD-PARTIAL', 6, [201, 409]), dispatch('HELD-PARTIAL', 6, [201, 409]),
  ]);
  const won = concurrent.find(result => result.id);
  assert.equal(concurrent.filter(result => result.shortages).length, 1);
  assert.deepEqual(won.lines[0].allocations.map(allocation => [allocation.receiptLineId, allocation.cartons]),
    [[second.lines[0].id, 4], [first.lines[0].id, 2]]);
  assert.equal((await stock('HELD-PARTIAL')).balances[0].cartons, 4);
  const drainedAge = (await age('HELD-PARTIAL')).age;
  assert.equal(drainedAge.length, 1);
  assert.deepEqual([drainedAge[0].receiptId, drainedAge[0].receivedAt, drainedAge[0].cartons, drainedAge[0].qty],
    [first.id, newerArrival, 4, 160]);
  console.log('PASS period reports: held and posted quantities, corrected packing and weight, legacy receipts and partial release.');
}

module.exports = { checkHeldReceiving };
