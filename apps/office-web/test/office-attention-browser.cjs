const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkOfficeAttention(api, fixture, accounts, browser, image, connectInbox) {
  const { warehouse, supplier, customer, product } = fixture;
  const { owner, worker, otherTrader } = accounts;
  const { page, path, present } = browser;
  const inbox = () => api('/staff/inbox?includeMessages=1', { token: owner.accessToken });
  const count = (body, category) => body.attention.find(row => row.warehouseId === warehouse && row.category === category)?.count ?? 0;
  const command = { warehouseId: warehouse, customerId: customer, clientOperationId: randomUUID(),
    lines: [{ supplierId: supplier, productId: product, brand: 'BROWSER-RELEASED', cartons: 1 }] };
  const send = () => api('/dispatches', { token: worker.accessToken, status: 201, json: command });
  await path(page, '/dispatch');
  const socket = await connectInbox(owner.accessToken);
  const signals = [];
  socket.on('staff.inbox', ({ notificationId }) => signals.push(notificationId));
  let dispatch, replay;
  try {
    [dispatch, replay] = await Promise.all([send(), send()]);
    const dispatchNotice = (await inbox()).items.find(item => item.dispatchId === dispatch.id);
    assert.ok(dispatchNotice);
    for (let attempt = 0; attempt < 40 && !signals.includes(dispatchNotice.id); attempt++) {
      await new Promise(resolve => setTimeout(resolve, 100));
    }
    assert.deepEqual(signals.filter(id => id === dispatchNotice.id), [dispatchNotice.id]);
  } finally {
    socket.close();
  }
  assert.deepEqual(replay, dispatch);
  const form = new FormData();
  form.set('uploadId', randomUUID());
  form.set('purpose', 'delivery_note');
  form.set('file', new Blob([image], { type: 'image/png' }), 'attention-note.png');
  await api('/files?warehouseId=' + warehouse, { token: worker.accessToken, form, status: 201 });

  const before = await inbox();
  assert.equal(count(before, 'dispatch'), 1);
  assert.equal(count(before, 'imports'), 1);
  assert.ok(count(before, 'receiving') > 0);
  const notices = before.items.filter(item => item.dispatchId === dispatch.id);
  assert.equal(notices.length, 1);
  for (const account of [worker, otherTrader]) {
    const denied = await api('/staff/inbox?includeMessages=1', { token: account.accessToken });
    assert.equal(denied.items.some(item => item.dispatchId === dispatch.id), false);
  }
  await api('/staff/inbox/read-attention', { token: otherTrader.accessToken, status: 403, method: 'PATCH',
    json: { warehouseId: warehouse, category: 'dispatch', through: before.attentionThrough } });

  const badge = (label, amount) => 'nav a[aria-label="' + label + ', ' + amount + ' unread"]';
  // The browser harness stubs Socket.IO. Reload exercises the inbox catch-up separately from the live signal above.
  await path(page, '/dispatch');
  await page.waitForSelector(badge('Dispatch', 1), { visible: true });
  await page.waitForSelector(badge('Invoice imports', 1), { visible: true });
  await page.click(badge('Dispatch', 1));
  await page.waitForSelector(badge('Dispatch', 1), { hidden: true });
  const after = await inbox();
  assert.equal(count(after, 'dispatch'), 0);
  assert.equal(count(after, 'receiving'), count(before, 'receiving'));
  assert.equal(count(after, 'imports'), 1);
  assert.equal(after.unreadCount, before.unreadCount - 1);
  assert.equal((await send()).id, dispatch.id);
  assert.equal(count(await inbox(), 'dispatch'), 0);

  await path(page, '/inbox?notification=' + notices[0].id);
  await present(page, dispatch.dispatchNo);
  assert.match(page.url(), /\/dispatch\//);

  // A newly created notice must survive reading an older snapshot for the same category.
  await api('/dispatches', { token: worker.accessToken, status: 201, json: { ...command, clientOperationId: randomUUID() } });
  await api('/staff/inbox/read-attention', { token: owner.accessToken, status: 204, method: 'PATCH',
    json: { warehouseId: warehouse, category: 'dispatch', through: before.attentionThrough } });
  assert.equal(count(await inbox(), 'dispatch'), 1);

  await path(page, '/dispatch');
  await page.waitForSelector(badge('Receiving', count(before, 'receiving')), { visible: true });
  await page.click(badge('Receiving', count(before, 'receiving')));
  await page.waitForSelector(badge('Receiving', count(before, 'receiving')), { hidden: true });
  await present(page, 'Review queue');
  assert.equal(count(await inbox(), 'receiving'), 0);
  const queue = await api('/warehouses/' + warehouse + '/receipt-reviews', { token: owner.accessToken });
  assert.ok(queue.reviews.some(review => review.stockState === 'held'));
  assert.equal(count(await inbox(), 'imports'), 1);
  await page.click(badge('Invoice imports', 1));
  await page.waitForSelector(badge('Invoice imports', 1), { hidden: true });
  assert.equal(count(await inbox(), 'imports'), 0);
  assert.equal(count(await inbox(), 'dispatch'), 1);
  console.log('PASS office attention: live worker dispatch badges, exact replay, scoped review/import acknowledgment, held receipts unchanged, and dispatch deep link.');
}

module.exports = { checkOfficeAttention };
