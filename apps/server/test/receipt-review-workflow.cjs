const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkReview(api, fixture) {
  const { warehouse, unassigned, owner, trader, worker, otherWorker, otherTrader, other, receipt, order } = fixture;
  const base = '/warehouses/' + warehouse + '/receipt-reviews';
  const send = (path, token, json, status = 200) => api(path, { token, json, status });
  assert.deepEqual(await api(base, { token: owner }), { reviews: [], nextCursor: null });
  const open = { receiptId: receipt.id, expectedRevision: 0, clientOperationId: randomUUID(), assigneeId: trader.id };
  await send(base, worker.token, open, 403);
  await send(base, owner, { ...open, assigneeId: worker.id }, 400);
  await send(base, owner, { ...open, assigneeId: otherTrader.id }, 400);
  const [created, duplicated] = await Promise.all([send(base, owner, open), send(base, owner, open)]);
  assert.deepEqual(duplicated, created);
  const path = base + '/' + created.id;
  const post = (action, token, revision, payload = {}, status = 200) =>
    send(path + '/' + action, token, { expectedRevision: revision, clientOperationId: randomUUID(), ...payload }, status);

  await api(path, { status: 401 });
  await api(path, { token: other, status: 403 });
  await api(path, { token: otherTrader.token, status: 403 });
  await api(path, { token: otherWorker, status: 404 });
  await api(path.replace(warehouse, unassigned), { token: otherTrader.token, status: 404 });
  assert.equal((await api(base, { token: otherWorker })).reviews.length, 0);
  await send(base, owner, { ...open, clientOperationId: randomUUID() }, 409);
  await send(base, owner, { ...open, assigneeId: null }, 409);

  const reviewed = await api(path, { token: worker.token });
  assert.equal(reviewed.orderId, order.id);
  assert.equal(reviewed.workerId, worker.id);
  assert.equal(reviewed.expectedLines[0].unitsPerCarton, order.lines.find(line => line.id === reviewed.expectedLines[0].orderLineId).qtyPerCarton);
  assert.equal(reviewed.actualRevisions[0].actorId, worker.id);
  assert.deepEqual(reviewed.history.map(event => event.action), ['opened']);
  for (const fields of [...reviewed.expectedLines, ...reviewed.actualRevisions[0].lines]) {
    for (const name of ['amount', 'cost', 'unitPrice', 'currency']) assert.equal(name in fields, false);
  }

  const successfulView = await post('view', trader.token, 1);
  assert.equal(successfulView.revision, 1);
  assert.ok((await api(path, { token: trader.token })).viewedAt);
  assert.equal((await api(path, { token: worker.token })).viewedAt, null);
  await post('view', trader.token, 1);
  await post('view', worker.token, 1);
  assert.equal((await api(path, { token: worker.token })).history.filter(event => event.action === 'viewed').length, 2);

  await post('reassign', trader.token, 1, { assigneeId: null }, 403);
  await post('reassign', owner, 1, { assigneeId: null });
  await post('return', trader.token, 2, { note: 'Check packing' }, 403);
  await post('reassign', owner, 2, { assigneeId: trader.id });
  await post('approve', worker.token, 3, {}, 403);
  const returnCommand = { expectedRevision: 3, clientOperationId: randomUUID(), note: 'Please check the packing.' };
  const returned = await send(path + '/return', trader.token, returnCommand);
  assert.equal(returned.status, 'returned');
  const returnedDetail = await api(path, { token: worker.token });
  const issueId = returnedDetail.issues.find(issue => issue.status === 'returned').id;
  await post('approve', owner, 4, {}, 409);
  await post('resolve', trader.token, 4, { issueId, note: 'Awaiting reply' }, 409);
  await post('reply', otherWorker, 4, { issueId, note: 'Wrong worker' }, 404);
  const stale = await post('reply', worker.token, 3, { issueId, note: 'Stale reply' }, 409);
  assert.equal(stale.currentRevision, 4);
  await post('reply', worker.token, 4, { issueId, note: 'Wrong line', lines: [{ receiptLineId: randomUUID(), cartons: 1 }] }, 400);

  const lineId = receipt.lines[0].id;
  const reply = { expectedRevision: 4, clientOperationId: randomUUID(), issueId, note: 'Recounted packing.',
    lines: [{ receiptLineId: lineId, cartons: 16, unitsPerCarton: 25, totalUnits: 400, observation: 'Mixed shipment' }] };
  const replies = await Promise.all([send(path + '/reply', worker.token, reply), send(path + '/reply', worker.token, reply)]);
  assert.deepEqual(replies[0], replies[1]);
  assert.equal(replies[0].revision, 5);
  await send(path + '/reply', worker.token, { ...reply, note: 'Changed after retry' }, 409);
  assert.deepEqual(await send(path + '/return', trader.token, returnCommand), returned);

  let revision = 5;
  const replied = await api(path, { token: trader.token });
  assert.equal(replied.viewedAt, null);
  assert.equal(replied.actualRevisions.length, 2);
  assert.equal(replied.actualRevisions[0].lines.find(line => line.receiptLineId === lineId).cartons, receipt.lines[0].cartons);
  assert.equal(replied.actualRevisions[1].lines.find(line => line.receiptLineId === lineId).totalUnits, 400);
  for (const issue of replied.issues) {
    const resolved = await post('resolve', trader.token, revision, { issueId: issue.id, note: 'Checked packing.' });
    revision = resolved.revision;
  }
  const approval = { expectedRevision: revision, clientOperationId: randomUUID() };
  const approved = await send(path + '/approve', trader.token, approval);
  assert.deepEqual(await send(path + '/approve', trader.token, approval), approved);
  await post('approve', trader.token, approved.revision, {}, 409);
  const finished = await api(path, { token: worker.token });
  assert.equal(finished.status, 'approved');
  assert.equal(finished.approvedBy, trader.id);
  assert.ok(finished.approvedAt);
  assert.equal(finished.history.filter(event => event.action === 'approved').length, 1);
  const officeDetail = await api(path, { token: trader.token });
  assert.deepEqual(finished.history.map(({ actorName, ...event }) => event),
    officeDetail.history.map(({ actorName, ...event }) => event));
  const names = new Map(officeDetail.history.map(event => [event.actorId, event.actorName]));
  const opener = finished.history.find(event => event.action === 'opened');
  assert.ok(opener.actorName?.trim());
  assert.ok(names.get(trader.id)?.trim());
  assert.notEqual(opener.actorName, names.get(trader.id));
  for (const event of finished.history) {
    assert.equal(event.actorName, event.actorId === worker.id ? null : names.get(event.actorId).trim());
    assert.ok(Number.isInteger(event.revision));
    assert.ok(Number.isFinite(Date.parse(event.createdAt)));
    assert.deepEqual(Object.keys(event).sort(),
      ['id', 'actorId', 'actorName', 'revision', 'action', 'issueId', 'assigneeId', 'note', 'createdAt'].sort());
    for (const key of ['email', 'phone', 'photoUrl', 'passwordHash', 'cost', 'price', 'unitPrice']) {
      assert.equal(key in event, false);
    }
  }
  assert.equal(finished.history.find(event => event.action === 'returned').actorId, trader.id);
  assert.equal(finished.history.find(event => event.action === 'replied').actorId, worker.id);
  assert.equal(finished.history.find(event => event.action === 'approved').actorName, names.get(trader.id));
  assert.equal(finished.history.find(event => event.action === 'returned').issueId, issueId);
  await api(path + '/approval', { token: trader.token, status: 404 });
  assert.deepEqual(await api('/receipts/' + receipt.id, { token: worker.token }), receipt);
  return finished;
}

module.exports = { checkReview };
