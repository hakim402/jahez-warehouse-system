const assert = require('node:assert/strict');
const { randomUUID, randomBytes } = require('node:crypto');
const { approvalDetails } = require('./receipt-approval-fixture.cjs');

async function checkStaffNotifications(api, fixture, staff) {
  const { warehouse, unassigned, supplier, customer, product, password, owner, trader, worker, other, reviewOwnerId } = fixture;
  const settings = '/warehouses/' + warehouse + '/staff-review-settings';
  const reviewRoot = '/warehouses/' + warehouse + '/receipt-reviews/';
  const getInbox = (token, query = '') => api('/staff/inbox' + query, { token });
  const inboxTask = async (token, reviewId, kind) => (await getInbox(token, '?limit=100')).items
    .filter(item => item.reviewId === reviewId && item.kind === kind);
  const login = (phone, deviceId) => api('/auth/login', { status: 201, json: { phone, password, deviceId } });
  const createOrder = async (brand) => {
    const order = await api('/orders', { token: trader, status: 201, json: {
      warehouseId: warehouse, supplierId: supplier, customerId: customer, lines: [{ productId: product, brand, cartons: 2, qtyPerCarton: 3 }],
    } });
    return api('/orders/' + order.id + '/confirm', { token: trader, method: 'POST' });
  };
  const receiptCommand = order => ({ warehouseId: warehouse, orderId: order.id, clientOperationId: randomUUID(),
    lines: [{ orderLineId: order.lines[0].id, cartons: 2 }] });
  const submit = (json, status = 200) => api('/receipts/confirm', { token: worker, json, status });
  const reviewCommand = (review, action, token, expectedRevision, fields = {}, status = 200) =>
    api(reviewRoot + review + '/' + action, { token, json: {
      expectedRevision, clientOperationId: randomUUID(), ...fields,
    }, status });

  const [reviewer, workerDevice, peer] = await Promise.all([
    login('0002', randomUUID()), login('0003', randomUUID()), login('0005', randomUUID()),
  ]);
  await api(settings, { token: trader, status: 403 });
  const otherWarehouseTrader = await login('0006', randomUUID());
  await api(settings, { token: owner, method: 'PUT', status: 400, json: {
    primaryReviewerId: otherWarehouseTrader.user.id, unreadMinutes: 1, escalationMinutes: 2,
  } });
  assert.deepEqual(await api(settings, { token: owner }), { primaryReviewerId: null, unreadMinutes: 30, escalationMinutes: 120 });
  const saved = { primaryReviewerId: reviewer.user.id, unreadMinutes: 1, escalationMinutes: 2 };
  await api(settings, { token: owner, method: 'PUT', json: saved });
  assert.deepEqual(await api(settings, { token: owner }), saved);
  await api(settings.replace(warehouse, unassigned), { token: other, status: 403 });

  const reviewSocket = await staff.socket(trader);
  const peerSocket = await staff.socket(peer.accessToken);
  const reviewSignals = [];
  const peerSignals = [];
  reviewSocket.on('staff.inbox', event => reviewSignals.push(event));
  peerSocket.on('staff.inbox', event => peerSignals.push(event));
  const rollbackOrder = await api('/orders', { token: trader, status: 201, json: {
    warehouseId: warehouse, supplierId: supplier, customerId: customer,
    lines: [{ productId: product, cartons: 2, qtyPerCarton: 3 }],
  } });
  staff.rejectNextEnqueue();
  await api('/orders/' + rollbackOrder.id + '/confirm', { token: trader, method: 'POST', status: 500 });
  assert.equal((await api('/orders/' + rollbackOrder.id, { token: trader })).status, 'draft');
  assert.equal((await getInbox(worker, '?limit=100')).items.filter(n => n.orderId === rollbackOrder.id).length, 0);
  const cancelledOrder = await createOrder('NOTIFICATION-CANCELLED');
  const cancelledNotice = (await getInbox(worker, '?limit=100')).items.find(n => n.orderId === cancelledOrder.id);
  await api('/orders/' + cancelledOrder.id + '/cancel', { token: trader, method: 'POST' });
  assert.equal(await staff.isCurrent(cancelledNotice.id), false);
  const order = await createOrder('NOTIFICATION-ROLLBACK');
  const receivingNotices = (await getInbox(worker, '?limit=100')).items.filter(n => n.kind === 'receiving' && n.orderId === order.id);
  assert.equal(receivingNotices.length, 1, 'one receiving notice per worker/order');
  const receivingNotice = receivingNotices[0];
  assert.equal(receivingNotice.reviewId, null);
  assert.equal(await staff.isCurrent(receivingNotice.id), true);
  await api('/staff/inbox/' + receivingNotice.id, { token: trader, status: 404 });
  await api('/staff/inbox/' + receivingNotice.id, { token: other, status: 404 });
  assert.equal((await getInbox(peer.accessToken, '?limit=100')).items.filter(n => n.kind === 'receiving' && n.orderId === order.id).length, 1);
  await api('/orders/' + order.id + '/confirm', { token: trader, method: 'POST', status: 400 });
  assert.equal((await getInbox(worker, '?limit=100')).items.filter(n => n.kind === 'receiving' && n.orderId === order.id).length, 1);
  await api('/staff/inbox/' + receivingNotice.id + '/open', { token: worker, method: 'PATCH' });
  assert.equal(await staff.isCurrent(receivingNotice.id), false);
  const payload = receiptCommand(order);
  const before = await staff.count(order.id, payload.clientOperationId);
  staff.rejectNextEnqueue();
  await submit(payload, 500);
  assert.deepEqual(await staff.count(order.id, payload.clientOperationId), before);
  assert.deepEqual(reviewSignals, []);
  const [receipt, replay] = await Promise.all([submit(payload), submit(payload)]);
  assert.deepEqual(replay, receipt);
  const [notice] = await inboxTask(trader, receipt.reviewId, 'submitted');
  assert.ok(notice?.id);
  assert.equal((await inboxTask(trader, receipt.reviewId, 'submitted')).length, 1);
  await staff.until(() => Promise.resolve(reviewSignals.some(event => event.notificationId === notice.id)), 'recipient live signal');
  assert.ok(!peerSignals.some(event => event.notificationId === notice.id));
  await api('/staff/inbox/' + notice.id, { token: owner, status: 404 });
  await api('/staff/inbox/' + notice.id, { token: peer.accessToken, status: 404 });
  await api('/staff/inbox/' + notice.id + '/open', { token: other, method: 'PATCH', status: 404 });
  const firstPage = await getInbox(trader, '?limit=1');
  assert.equal(firstPage.items.length, 1);
  if (firstPage.nextCursor) {
    const next = await getInbox(trader, '?limit=1&after=' + firstPage.nextCursor);
    assert.notEqual(next.items[0]?.id, firstPage.items[0].id);
  }
  const review = await api(reviewRoot + receipt.reviewId, { token: trader });
  assert.equal(review.assigneeId, reviewer.user.id);
  assert.equal(review.history[0].assigneeId, reviewer.user.id);
  const open = await api('/staff/inbox/' + notice.id + '/open', { token: trader, method: 'PATCH' });
  assert.ok(open.openedAt);
  assert.deepEqual(await api('/staff/inbox/' + notice.id + '/open', { token: trader, method: 'PATCH' }), open);
  assert.equal((await api(reviewRoot + receipt.reviewId, { token: trader })).viewedAt, null);
  reviewSocket.disconnect();
  const returned = { clientOperationId: randomUUID(), note: 'Check the private test observation.' };
  const returnedAck = await reviewCommand(receipt.reviewId, 'return', trader, 1, returned);
  assert.deepEqual(await reviewCommand(receipt.reviewId, 'return', trader, 1, returned), returnedAck);
  const [correction] = await inboxTask(worker, receipt.reviewId, 'returned');
  assert.equal((await inboxTask(worker, receipt.reviewId, 'returned')).length, 1);
  assert.ok(correction.issueId);
  assert.equal(JSON.stringify(correction).includes('private test observation'), false);
  await reviewCommand(receipt.reviewId, 'reply', worker, 2, { issueId: correction.issueId, note: 'Checked.' });
  const [reply] = await inboxTask(trader, receipt.reviewId, 'replied');
  assert.ok(reply.id);
  assert.ok(!reviewSignals.some(event => event.notificationId === reply.id));
  const reconnected = await staff.socket(trader);
  assert.ok((await getInbox(trader)).items.some(item => item.id === reply.id));
  reconnected.disconnect();
  await reviewCommand(receipt.reviewId, 'resolve', trader, 3, { issueId: correction.issueId, note: 'Resolved.' });
  await reviewCommand(receipt.reviewId, 'approve', trader, 4, { approval: approvalDetails() });
  assert.equal((await inboxTask(worker, receipt.reviewId, 'approved')).length, 1);

  const pending = await submit(receiptCommand(await createOrder('NOTIFICATION-CLOCKS')));
  await staff.age(pending.reviewId, 3);
  const dashboard = await api('/receipt-reviews/dashboard?overdue=true', { token: owner });
  assert.ok(dashboard.reviews.some(item => item.id === pending.reviewId));
  await reviewCommand(pending.reviewId, 'view', trader, 1);
  await staff.sweep();
  assert.equal((await inboxTask(trader, pending.reviewId, 'unread')).length, 0);
  const [overdue] = await inboxTask(owner, pending.reviewId, 'overdue');
  assert.ok(overdue.id);
  assert.equal(await staff.isCurrent(overdue.id), true);
  await reviewCommand(pending.reviewId, 'reassign', owner, 1, { assigneeId: reviewOwnerId });
  assert.equal(await staff.isCurrent(overdue.id), false);
  await staff.deliver(overdue.id);
  assert.deepEqual(staff.attempts(overdue.id), []);
  await staff.sweep();
  assert.equal((await inboxTask(owner, pending.reviewId, 'overdue')).length, 1);

  const noView = await submit(receiptCommand(await createOrder('NOTIFICATION-UNREAD')));
  const [unreadTarget] = await inboxTask(trader, noView.reviewId, 'submitted');
  await api('/staff/inbox/' + unreadTarget.id + '/open', { token: trader, method: 'PATCH' });
  await staff.age(noView.reviewId, 1.5);
  await staff.sweep();
  const [reminder] = await inboxTask(trader, noView.reviewId, 'unread');
  assert.ok(reminder.id);
  assert.equal((await inboxTask(owner, noView.reviewId, 'overdue')).length, 0);
  assert.equal(await staff.isCurrent(reminder.id), true);
  await reviewCommand(noView.reviewId, 'view', trader, 1);
  assert.equal(await staff.isCurrent(reminder.id), false);

  const bind = (token, provider, installationId, target, status = 200) =>
    api('/staff/push', { token, method: 'PUT', status, json: { provider, installationId, target } });
  const web = suffix => ({ endpoint: 'https://fcm.googleapis.com/fcm/send/' + suffix,
    keys: { p256dh: randomBytes(65).toString('base64url'), auth: randomBytes(16).toString('base64url') } });
  const firstInstall = randomUUID(), secondInstall = randomUUID(), workerInstall = randomUUID();
  const [first, second, mobile] = await Promise.all([
    login('0002', firstInstall), login('0002', secondInstall), login('0003', workerInstall),
  ]);
  const firstBrowser = web('retry'), secondBrowser = web('accepted');
  const unusedInstall = randomUUID();
  const unboundSession = await login('0005', unusedInstall);
  await login('0003', unusedInstall);
  await bind(unboundSession.accessToken, 'apns', unusedInstall, { token: 'e'.repeat(64) }, 409);
  await bind(first.accessToken, 'web', firstInstall, { ...firstBrowser, endpoint: 'https://127.0.0.1/' }, 400);
  await bind(first.accessToken, 'web', randomUUID(), firstBrowser, 409);
  await bind(first.accessToken, 'web', firstInstall, firstBrowser);
  await bind(second.accessToken, 'web', secondInstall, secondBrowser);
  await bind(mobile.accessToken, 'apns', workerInstall, { token: 'a'.repeat(64) });
  await bind(mobile.accessToken, 'xiaomi', workerInstall, { token: 'synthetic-xiaomi-token' });
  const soundGeneration = await staff.bindingGeneration('apns', workerInstall);
  await bind(mobile.accessToken, 'apns', workerInstall, { token: 'a'.repeat(64), sound: false });
  assert.equal(await staff.bindingGeneration('apns', workerInstall), soundGeneration, 'sound change preserves delivery deduplication');
  await bind(mobile.accessToken, 'apns', workerInstall, { token: 'a'.repeat(64), sound: 'invalid' }, 400);
  await bind(mobile.accessToken, 'apns', workerInstall, { token: 'a'.repeat(64), sound: true });
  const deliveryOrder = await createOrder('NOTIFICATION-RETRY');
  const readyPush = (await getInbox(worker, '?limit=100')).items.find(n => n.orderId === deliveryOrder.id);
  await staff.until(() => Promise.resolve(staff.attempts(readyPush.id).length === 2), 'new receiving push reaches both mobile routes');
  assert.equal(staff.audible(readyPush.id), true, 'new receiving order is audible');
  staff.failOnce(firstBrowser.endpoint);
  const delivery = await submit(receiptCommand(deliveryOrder));
  const [deliveryNotice] = await inboxTask(trader, delivery.reviewId, 'submitted');
  await staff.until(() => staff.waitForRetry(deliveryNotice.id), 'queued browser retry', 45_000);
  await staff.until(() => Promise.resolve(staff.attempts(deliveryNotice.id).length === 3), 'browser provider retry', 40_000);
  assert.equal(staff.attempts(deliveryNotice.id).filter(call => call === firstBrowser.endpoint).length, 2);
  assert.equal(staff.attempts(deliveryNotice.id).filter(call => call === secondBrowser.endpoint).length, 1);
  assert.equal(staff.audible(deliveryNotice.id), false, 'routine Office submission is silent');

  const beforeRevoke = await submit(receiptCommand(await createOrder('NOTIFICATION-VENDOR')));
  await reviewCommand(beforeRevoke.reviewId, 'return', trader, 1, { note: 'Verify packing on both mobile providers.' });
  const [vendorNotice] = await inboxTask(worker, beforeRevoke.reviewId, 'returned');
  await staff.until(() => Promise.resolve(staff.attempts(vendorNotice.id).length === 2), 'both mobile push providers');
  assert.deepEqual(staff.attempts(vendorNotice.id).sort(), ['a'.repeat(64), 'synthetic-xiaomi-token']);
  assert.equal(staff.audible(vendorNotice.id), true, 'returned worker request is audible');
  await api('/auth/sessions/' + mobile.sessionId, { token: owner, method: 'DELETE' });
  await api('/staff/push', { token: mobile.accessToken, status: 401 });
  const replacement = await login('0005', workerInstall);
  await bind(replacement.accessToken, 'apns', workerInstall, { token: 'b'.repeat(64) });
  await bind(replacement.accessToken, 'apns', workerInstall, { token: 'c'.repeat(64) });
  const newAccount = await login('0003', workerInstall);
  await bind(replacement.accessToken, 'apns', workerInstall, { token: 'c'.repeat(64) }, 409);
  await bind(newAccount.accessToken, 'apns', workerInstall, { token: 'd'.repeat(64) });
  staff.expire('d'.repeat(64));
  await reviewCommand(delivery.reviewId, 'return', trader, 1, { note: 'Check observed packing.' });
  const [mobileNotice] = await inboxTask(worker, delivery.reviewId, 'returned');
  await staff.until(() => Promise.resolve(staff.attempts(mobileNotice.id).length === 1), 'APNs provider delivery');
  assert.deepEqual(staff.attempts(mobileNotice.id), ['d'.repeat(64)]);
  await staff.until(() => staff.isDetached('apns', workerInstall), 'expired push binding cleanup');
  await api('/auth/logout', { token: newAccount.accessToken, method: 'POST' });
  await api('/staff/push', { token: newAccount.accessToken, status: 401 });

  await bind(second.accessToken, 'web', secondInstall, secondBrowser);
  await api('/staff/push/web', { token: second.accessToken, method: 'DELETE', status: 204 });
  assert.ok(await staff.isDetached('web', secondInstall));

  await api(settings, { token: owner, method: 'PUT', json: { ...saved, primaryReviewerId: null } });
  const withoutReviewer = await submit(receiptCommand(await createOrder('NOTIFICATION-UNASSIGNED')));
  assert.equal((await inboxTask(owner, withoutReviewer.reviewId, 'submitted')).length, 1);
  assert.equal((await inboxTask(trader, withoutReviewer.reviewId, 'submitted')).length, 0);
  const unassignedTasks = await api('/receipt-reviews/dashboard?unassigned=true', { token: owner });
  assert.ok(unassignedTasks.reviews.some(item => item.id === withoutReviewer.reviewId && item.nextActor.kind === 'owner'));
}

module.exports = { checkStaffNotifications };
