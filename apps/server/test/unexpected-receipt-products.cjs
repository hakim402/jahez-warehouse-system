const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { approvalDetails } = require('./receipt-approval-fixture.cjs');

async function checkUnexpectedProducts(api, fixture, pool, enableReceiptReview) {
  const { warehouse, unassigned, supplier, customer, product, password } = fixture;
  const login = async phone => (await api('/auth/login', { json: { phone, password }, status: 201 })).accessToken;
  const [owner, trader, worker, other, peer] = await Promise.all(['0001', '0002', '0003', '0004', '0005'].map(login));
  const reviews = '/warehouses/' + warehouse + '/receipt-reviews/';
  const catalog = await api('/receipts/catalog?warehouseId=' + warehouse, { token: worker });
  assert.ok(catalog.some(item => item.id === product));
  assert.ok(catalog.every(item => Object.keys(item).every(key => ['id', 'nameAr', 'nameEn', 'nameCn', 'modelNo', 'photoUrl'].includes(key))));
  await api('/receipts/catalog?warehouseId=' + unassigned, { token: worker, status: 403 });
  await api('/receipts/catalog?warehouseId=' + warehouse, { token: other, status: 403 });
  const charger = await api('/products', { token: owner, status: 201, json: { nameEn: 'Verified chargers', nameAr: 'شواحن', nameCn: '充电器', sku: 'CHARGERS' } });
  assert.equal((await api('/receipts/catalog?warehouseId=' + warehouse + '&q=VERIFIED%20CHARGERS', { token: worker })).length, 1);
  assert.equal((await api('/receipts/catalog?warehouseId=' + warehouse + '&q=' + encodeURIComponent('充电器'), { token: worker }))[0].id, charger.id);
  await api('/receipts/catalog?warehouseId=' + warehouse + '&q=' + 'a'.repeat(201), { token: worker, status: 400 });
  const createOrder = async () => {
    const order = await api('/orders', { token: trader, status: 201, json: { warehouseId: warehouse, supplierId: supplier,
      customerId: customer, lines: [{ productId: product, cartons: 10, qtyPerCarton: 40 }] } });
    return api('/orders/' + order.id + '/confirm', { token: trader, method: 'POST' });
  };
  const disabledOrder = await createOrder();
  await api('/receipts/confirm', { token: worker, status: 409, json: {
    clientOperationId: randomUUID(), warehouseId: warehouse, orderId: disabledOrder.id,
    lines: [{ receiptLineId: randomUUID(), unexpectedKind: 'additional', observedName: 'Unidentified chargers', cartons: 2, unitsPerCarton: 40 }],
  } });
  await enableReceiptReview();
  const detail = id => api(reviews + id, { token: owner });
  const command = (id, action, revision, fields, status = 200, token = owner) => api(reviews + id + '/' + action, {
    token, status, json: { clientOperationId: randomUUID(), expectedRevision: revision, ...fields },
  });
  for (const [kind, known, orderedCartons, create, same] of [['wrong', false, 8, false], ['additional', true, 10, false], ['wrong', false, 8, true], ['wrong', true, 8, false, true]]) {
    const resolvedProduct = same ? product : charger.id;
    const actualName = same ? catalog.find(item => item.id === product).nameEn : create ? 'New verified chargers' : 'Verified chargers';
    const order = await createOrder();
    const lineId = randomUUID();
    const payload = { clientOperationId: randomUUID(), warehouseId: warehouse, orderId: order.id, lines: [
      { orderLineId: order.lines[0].id, cartons: orderedCartons, unitsPerCarton: 40 },
      { receiptLineId: lineId, orderLineId: kind === 'wrong' ? order.lines[0].id : null,
        unexpectedKind: kind, observedName: 'Observed chargers', ...(known ? { productId: resolvedProduct } : {}),
        cartons: 2, unitsPerCarton: 40, modelNo: 'CHARGER-40' },
    ] };
    const [receipt, replay] = await Promise.all([0, 1].map(() => api('/receipts/confirm', { token: worker, json: payload })));
    assert.deepEqual(receipt, replay);
    assert.equal(receipt.stockState, 'held');
    assert.equal(receipt.lines.find(line => line.id === lineId).productId, known ? resolvedProduct : null);
    const sync = await api('/sync/push', { token: worker, status: 201, json: { operations: [payload] } });
    assert.deepEqual(sync.results[0].receipt, receipt);
    await api('/receipts/confirm', { token: worker, status: 409, json: { ...payload, lines: payload.lines.slice(0, 1) } });
    await api(reviews + receipt.reviewId, { token: peer, status: 404 });
    await command(receipt.reviewId, 'identify', 1, { receiptLineId: lineId, productId: resolvedProduct,
      disposition: 'accepted', note: 'Verified' }, 403, worker);
    let current = await detail(receipt.reviewId);
    const original = JSON.stringify(current.actualRevisions[0]);
    assert.equal((await api('/orders/' + order.id, { token: owner })).lines[0].pendingUnits, orderedCartons * 40);
    for (const issue of current.issues) {
      const next = await command(receipt.reviewId, 'resolve', current.revision, { issueId: issue.id, note: 'Reviewed actual delivery' });
      current = { ...current, revision: next.revision };
    }
    await command(receipt.reviewId, 'approve', current.revision, { approval: approvalDetails() }, 409);
    const image = await require('../node_modules/sharp')({ create: { width: 8, height: 8, channels: 3, background: '#7b57fc' } }).png().toBuffer();
    const form = new FormData();
    form.set('uploadId', randomUUID()); form.set('purpose', 'piece_photo'); form.set('entityType', 'receipt_line');
    form.set('entityId', lineId); form.set('file', new Blob([image], { type: 'image/png' }), 'item.png');
    const uploaded = await api('/files?warehouseId=' + warehouse, { token: worker, status: 201, form });
    const repeated = await api('/files?warehouseId=' + warehouse, { token: worker, status: 201, form });
    assert.equal(uploaded.id, repeated.id);
    await api('/files/' + uploaded.id, { token: other, status: 404 });
    const manifest = await api('/receipts/' + receipt.id + '/evidence', { token: worker });
    assert.equal(manifest.receiptId, receipt.id);
    assert.equal(manifest.warehouseId, warehouse);
    const entry = manifest.entries.find(row => row.id === uploaded.id);
    assert.ok(entry && entry.uploadId && entry.purpose === 'piece_photo' && entry.entityId === lineId);
    assert.equal(entry.contentType, 'image/png');
    assert.ok(Number.isInteger(entry.sizeBytes) && entry.sha256 && entry.createdAt);
    for (const row of manifest.entries) {
      for (const key of ['originalName', 'uploadedBy', 'provider', 'objectKey', 'size']) assert.equal(key in row, false);
    }
    assert.equal(manifest.supplierPaperwork.uploaded, false);
    for (const issue of manifest.issues) {
      for (const row of issue.required) {
        const matching = manifest.entries.filter(entry => entry.purpose === row.purpose &&
          (issue.receiptLineId == null || entry.entityType === 'receipt' || entry.entityId === issue.receiptLineId));
        assert.equal(row.fulfilled, matching.length > 0);
      }
    }
    assert.deepEqual((await api('/receipts/' + receipt.id + '/evidence?after=' + entry.id, { token: worker })).entries, []);
    for (const denied of [peer, other]) {
      await api('/receipts/' + receipt.id + '/evidence', { token: denied, status: 404 });
      await api('/files/' + uploaded.id + '/content', { token: denied, status: 404 });
    }
    const officeManifest = await api('/receipts/' + receipt.id + '/evidence', { token: owner });
    assert.deepEqual(officeManifest.entries, manifest.entries);
    const paperForm = new FormData();
    paperForm.set('uploadId', randomUUID()); paperForm.set('purpose', 'supplier_receipt');
    paperForm.set('entityType', 'receipt'); paperForm.set('entityId', receipt.id);
    paperForm.set('file', new Blob([image], { type: 'image/png' }), 'invoice.png');
    const paper = await api('/files?warehouseId=' + warehouse, { token: worker, status: 201, form: paperForm });
    assert.deepEqual(Object.keys(paper).sort(), ['contentType', 'entityId', 'entityType', 'id', 'purpose', 'uploadId', 'warehouseId']);
    const withPaper = await api('/receipts/' + receipt.id + '/evidence', { token: worker });
    assert.equal(withPaper.supplierPaperwork.uploaded, true);
    assert.ok(withPaper.entries.every(row => row.purpose !== 'supplier_receipt'));
    await api('/files/' + paper.id, { token: worker, status: 403 });
    await api('/files/' + paper.id + '/content', { token: worker, status: 403 });
    assert.equal((await api('/receipts/' + receipt.id + '/evidence', { token: owner })).supplierPaperwork.uploaded, true);
    await command(receipt.reviewId, 'approve', current.revision, { approval: approvalDetails() }, 409);
    const held = await command(receipt.reviewId, 'identify', current.revision, { receiptLineId: lineId, productId: resolvedProduct,
      disposition: 'held', note: 'Keep for decision' });
    current.revision = held.revision;
    await command(receipt.reviewId, 'approve', current.revision, { approval: approvalDetails() }, 409);
    const identity = { clientOperationId: randomUUID(), expectedRevision: current.revision, receiptLineId: lineId,
      ...(create ? { newProduct: { nameEn: 'New verified chargers', nameAr: 'شواحن', nameCn: '充电器', sku: randomUUID() } } : { productId: resolvedProduct }),
      disposition: 'accepted', note: 'Verified actual product, accepted as separate stock' };
    const identified = await api(reviews + receipt.reviewId + '/identify', { token: owner, json: identity });
    assert.deepEqual(await api(reviews + receipt.reviewId + '/identify', { token: owner, json: identity }), identified);
    await command(receipt.reviewId, 'identify', current.revision, { ...identity, clientOperationId: randomUUID() }, 409);
    current = await detail(receipt.reviewId);
    const workerDetail = await api(reviews + receipt.reviewId, { token: worker });
    assert.deepEqual(workerDetail.history.map(({ actorName, ...row }) => row),
      current.history.map(({ actorName, ...row }) => row));
    const identities = workerDetail.history.filter(row => row.action === 'identity_resolved');
    assert.ok(identities.length > 0);
    assert.ok(identities.every(row => row.actorName?.trim() && row.actorId === current.history.find(event => event.action === 'identity_resolved').actorId));
    assert.ok(workerDetail.history.filter(row => row.actorId === workerDetail.workerId).every(row => row.actorName === null));
    const actualId = current.actualRevisions.at(-1).lines.find(line => line.receiptLineId === lineId).productId;
    assert.equal(JSON.stringify(current.actualRevisions[0]), original);
    if (create) {
      const issueId = current.issues.find(issue => issue.receiptLineId === lineId).id;
      const reopened = await command(receipt.reviewId, 'return', current.revision, { note: 'Reconfirm actual name' });
      current = await detail(receipt.reviewId);
      const returnedIssue = current.issues.find(issue => issue.status === 'returned').id;
      const reply = { clientOperationId: randomUUID(), expectedRevision: reopened.revision, issueId: returnedIssue,
        note: 'Reconfirmed actual item', lines: [{ receiptLineId: lineId, observedName: 'Recounted chargers' }] };
      const replies = await Promise.all([0, 1].map(() => api(reviews + receipt.reviewId + '/reply', { token: worker, json: reply })));
      assert.deepEqual(replies[0], replies[1]);
      await api(reviews + receipt.reviewId + '/reply', { token: worker, status: 409, json: { ...reply, clientOperationId: randomUUID() } });
      current = await detail(receipt.reviewId);
      assert.equal(current.actualRevisions.at(-1).lines.find(line => line.receiptLineId === lineId).disposition, 'held');
      assert.equal(JSON.stringify(current.actualRevisions[0]), original);
      await command(receipt.reviewId, 'resolve', current.revision, { issueId: returnedIssue, note: 'Correction reviewed' });
      current = await detail(receipt.reviewId);
      await command(receipt.reviewId, 'approve', current.revision, { approval: approvalDetails() }, 409);
      await command(receipt.reviewId, 'identify', current.revision, { receiptLineId: lineId, productId: actualId,
        disposition: 'accepted', note: 'Accept corrected identity separately' });
      current = await detail(receipt.reviewId);
      assert.ok(current.issues.some(issue => issue.id === issueId));
      assert.equal((await api('/files/' + uploaded.id, { token: worker })).entityId, lineId);
    }
    const approve = { clientOperationId: randomUUID(), expectedRevision: current.revision, approval: approvalDetails() };
    const [approved, duplicate] = await Promise.all([0, 1].map(() => api(reviews + receipt.reviewId + '/approve', { token: owner, json: approve })));
    assert.deepEqual(approved, duplicate);
    assert.deepEqual(await api(reviews + receipt.reviewId + '/identify', { token: owner, json: identity }), identified);
    const released = await api('/receipts/' + receipt.id, { token: worker });
    assert.equal(released.stockMovements.length, 2);
    assert.ok(released.stockMovements.some(line => line.productId === product && line.qty === orderedCartons * 40));
    assert.ok(released.stockMovements.some(line => line.productId === actualId && line.qty === 80));
    assert.equal(released.approvedLines.find(line => line.id === lineId).totalUnits, 80);
    assert.equal(released.orderBalance[0].remainingUnits, 400 - orderedCartons * 40);
    assert.ok(released.approvedLines.every(line => Object.keys(line.product).every(key =>
      ['nameAr', 'nameEn', 'nameCn', 'modelNo', 'photoUrl'].includes(key))));
    const { goodsReceived, orderVsReceived } = require('../dist/modules/exports/reports/builders');
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      await client.query("SELECT set_config('app.tenant_id', w.tenant_id::text, true), set_config('app.user_id', u.id::text, true) FROM warehouses w JOIN users u ON u.tenant_id=w.tenant_id AND u.phone='0001' WHERE w.id=$1", [warehouse]);
      const report = await goodsReceived(client, warehouse, {});
      const rows = report.rows.filter(row => row.receiptNo === receipt.receiptNo);
      assert.equal(rows.length, 2);
      assert.ok(rows.some(row => row.product === actualName && row.qty === 80));
      const comparison = await orderVsReceived(client, warehouse, { orderId: order.id });
      assert.equal(comparison.rows[0].orderedQty - comparison.rows[0].receivedQty, 400 - orderedCartons * 40);
      const { approvedReceipt } = require('../dist/modules/exports/reports/jahez-workbook');
      const { buildWorkbook } = require('../dist/modules/exports/reports/excel');
      const book = new (require('../node_modules/exceljs').Workbook)();
      await book.xlsx.load(await buildWorkbook(await approvedReceipt(client, warehouse, { receiptId: receipt.id }), client));
      const sheet = book.getWorksheet(1);
      const approvedRows = [10, 11].map(row => ({ cartons: sheet.getCell('J' + row).value,
        units: sheet.getCell('L' + row).value.result, name: sheet.getCell('G' + row).value }));
      assert.deepEqual(approvedRows.map(row => [row.cartons, row.units]).sort((a, b) => a[0] - b[0]),
        [[2, 80], [orderedCartons, orderedCartons * 40]]);
      assert.equal(approvedRows.find(row => row.units === 80).name, actualName);
    } finally { await client.query('ROLLBACK'); client.release(); }
    const balance = await api('/orders/' + order.id, { token: owner });
    assert.equal(balance.lines[0].approvedUnits, orderedCartons * 40);
    assert.equal(balance.lines[0].remainingUnits, 400 - orderedCartons * 40);
    const snapshot = await api(reviews + receipt.reviewId + '/approval', { token: owner });
    assert.equal(snapshot.lines.find(line => line.receiptLineId === lineId).nameEn, actualName);
    const movements = await pool.query("SELECT * FROM stock_movements WHERE ref_id = $1 AND kind = 'receipt'", [receipt.id]);
    assert.equal(movements.rowCount, 2);
    if (create) {
      const dispatch = await api('/dispatches', { token: worker, status: 201, json: {
        clientOperationId: randomUUID(), warehouseId: warehouse, customerId: customer,
        lines: [{ supplierId: supplier, productId: actualId, cartons: 1 }],
      } });
      assert.equal(dispatch.lines[0].productId, actualId);
      assert.equal(dispatch.lines[0].product.nameEn, 'New verified chargers');
      assert.equal(dispatch.lines[0].product.sku, undefined);
    }
  }
  console.log('PASS unexpected products: wrong/additional/unknown, atomic match/create replay, held/evidence gates, actual stock, PO balance, immutable originals, tenant/role/file boundaries.');
}
module.exports = { checkUnexpectedProducts };
