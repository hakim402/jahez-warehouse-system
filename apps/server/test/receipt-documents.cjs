const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { writeFile } = require('node:fs/promises');
const { join } = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { approvalDetails } = require('./receipt-approval-fixture.cjs');

async function checkReceiptDocuments(api, fixture, Workbook, hooks) {
  const { warehouse, unassigned, owner, trader, worker, other, otherTrader, product, customer, supplier } = fixture;
  const scope = '?warehouseId=' + warehouse;
  const reviewRoot = '/warehouses/' + warehouse + '/receipt-reviews/';
  const voucherPath = receipt => '/exports/receipt-voucher/' + receipt.id + scope;
  const createExport = (kind, filters, token = trader, status = 201, warehouseId = warehouse) =>
    api('/exports', { token, status, json: { warehouseId, kind, filters } });
  const exportFile = (job, token, status = 200) => api('/exports/' + job.id + '/file', { token, status, binary: true });
  const waitFor = async (job, status = 'completed') => {
    const deadline = Date.now() + 180_000;
    do {
      const current = await api('/exports/' + job.id, { token: trader });
      if (current.status === status) return current;
      if (current.status === 'failed' && status !== 'failed') throw new Error('Document job failed');
      await delay(200);
    } while (Date.now() < deadline);
    throw new Error('Document job did not reach ' + status);
  };
  const save = async (name, bytes) => {
    if (process.env.STEP126_ARTIFACTS && hooks.profile === 'international') {
      await writeFile(join(process.env.STEP126_ARTIFACTS, name), bytes);
    }
  };
  const createOrder = async (brand, count, orderedCartons = 10) => {
    const order = await api('/orders', { token: trader, status: 201, json: { warehouseId: warehouse, supplierId: supplier,
      customerId: customer, lines: Array.from({ length: count }, (_, index) => ({
        productId: product, brand, size: 'SIZE-' + (index + 1), cartons: orderedCartons, qtyPerCarton: 40,
        unitPrice: '2.5000', lengthCm: 50, widthCm: 40, heightCm: 30, cbm: 0.06 * orderedCartons, weight: 2 * orderedCartons,
      })),
    } });
    return api('/orders/' + order.id + '/confirm', { token: trader, method: 'POST' });
  };
  const receive = (order, cartons, unitsPerCarton, workerNote) =>
    api('/receipts/confirm', { token: worker, json: { warehouseId: warehouse, orderId: order.id,
      clientOperationId: randomUUID(), workerNote, lines: order.lines.map(line => ({
        orderLineId: line.id, cartons, unitsPerCarton, lengthCm: 50, widthCm: 40, heightCm: 30, weightKg: cartons * 2,
      })),
    } });
  const approve = async (receipt, details, concurrent = false) => {
    const path = reviewRoot + receipt.reviewId;
    const review = await api(path, { token: owner });
    let revision = review.revision;
    for (const issue of review.issues) {
      const resolved = await api(path + '/resolve', { token: owner, json: {
        issueId: issue.id, expectedRevision: revision, clientOperationId: randomUUID(), note: 'PRIVATE-OFFICE-RESOLUTION',
      } });
      revision = resolved.revision;
    }
    const json = { expectedRevision: revision, clientOperationId: randomUUID(), approval: details };
    const submit = () => api(path + '/approve', { token: owner, json });
    if (concurrent) {
      const [first, second] = await Promise.all([submit(), submit()]);
      assert.deepEqual(first, second);
    } else await submit();
  };
  const workbook = async (job, file) => {
    await waitFor(job);
    const bytes = await exportFile(job, trader);
    const book = new Workbook();
    await book.xlsx.load(bytes);
    await save(file, bytes);
    return book.getWorksheet(1);
  };

  const order = await createOrder('DOCUMENT-MATCH', 1);
  const held = await receive(order, 16, 25, 'PRIVATE-WORKER-OBSERVATION');
  await api(voucherPath(held), { token: trader, status: 404 });
  const receiptFilter = { receiptId: held.id };
  await createExport('receipt_voucher', receiptFilter, trader, 404);
  await createExport('approved_receipt', receiptFilter, trader, 404);
  hooks.failNextVoucherWrite(held.id);
  await approve(held, approvalDetails({
    customerName: 'عميل تجريبي', recipient: 'المستلم التجريبي', shippingMark: 'VOUCHER-PRINT',
    customerNotes: 'Customer-facing note only. ملاحظة للعميل',
    pricing: { decision: 'priced', currency: 'USD', ratePerCbm: '19.99' },
  }), true);
  const original = await api(voucherPath(held), { token: trader });
  await waitFor(original, 'failed');
  const failed = await exportFile(original, trader, 409);
  assert.ok(failed.length > 0);
  const [firstRetry, secondRetry] = await Promise.all([
    createExport('receipt_voucher', receiptFilter), createExport('receipt_voucher', receiptFilter, owner),
  ]);
  assert.equal(firstRetry.id, original.id);
  assert.equal(secondRetry.id, original.id);
  const completed = await waitFor(original);
  assert.equal(completed.fileName, 'goods-receipt-' + held.receiptNo + '.pdf');
  const pdf = await exportFile(completed, trader);
  assert.equal(pdf.subarray(0, 5).toString(), '%PDF-');
  assert.deepEqual(await exportFile(completed, owner), pdf);
  assert.equal((await createExport('receipt_voucher', receiptFilter)).id, completed.id);
  assert.equal(await hooks.jobCount(held.id, 'receipt_voucher'), 1);
  await api(voucherPath(held), { token: worker, status: 403 });
  await api(voucherPath(held), { token: other, status: 404 });
  await api(voucherPath(held), { token: otherTrader, status: 404 });
  await exportFile(completed, worker, 403);
  await exportFile(completed, otherTrader, 404);
  await createExport('approved_receipt', receiptFilter, worker, 403);
  await createExport('approved_receipt', receiptFilter, otherTrader, 404, unassigned);
  await save('priced.pdf', pdf);

  const ordered = await workbook(await createExport('purchase_order', { orderId: order.id }), 'ordered.xlsx');
  await createExport('customer_delivery_excel', receiptFilter, trader, 400);
  const actualJob = await createExport('approved_receipt', receiptFilter);
  assert.equal((await createExport('approved_receipt', receiptFilter)).id, actualJob.id);
  const actual = await workbook(actualJob, 'actual.xlsx');
  for (const [sheet, cartons, unitsPerCarton, cbm, weight] of [[ordered, 10, 40, 0.6, 20], [actual, 16, 25, 0.96, 32]]) {
    assert.deepEqual(['J10', 'K10'].map(cell => sheet.getCell(cell).value), [cartons, unitsPerCarton]);
    assert.equal(sheet.getCell('J10').numFmt, '#,##0');
    assert.equal(sheet.getCell('L10').value.result, 400);
    assert.equal(sheet.getCell('L14').value.result, 400);
    assert.equal(sheet.getCell('P10').value.formula, 'ROUND(O10*J10,6)');
    assert.equal(sheet.getCell('R10').value.formula, 'ROUND(Q10*J10,3)');
    assert.equal(sheet.getCell('P10').value.result, cbm);
    assert.equal(sheet.getCell('R10').value.result, weight);
    assert.equal(sheet.pageSetup.printArea, 'A1:R14');
    assert.equal(sheet.pageSetup.fitToPage, true);
    assert.equal(sheet.properties.outlineProperties, undefined);
    assert.equal(sheet.getCell('F10').value, 'منتج تجريبي');
    assert.equal(sheet.getCell('H10').value, '测试商品');
    assert.equal(sheet.getImages().length, 2);
    assert.deepEqual(sheet.getImages().find(image => image.range.tl.nativeCol === 2).range.tl.nativeRow, 9);
  }
  assert.equal(actual.getCell('M10').value, null);
  await exportFile(actualJob, otherTrader, 404);

  const partialOrder = await createOrder('DOCUMENT-PARTIAL', 1);
  const partial = await receive(partialOrder, 4, 40);
  await approve(partial, approvalDetails({ shippingMark: 'UNPRICED-PARTIAL' }));
  const partialJob = await waitFor(await api(voucherPath(partial), { token: trader }));
  assert.notEqual(partialJob.id, original.id);
  assert.equal((await api('/orders/' + partialOrder.id, { token: trader })).status, 'partly_received');
  const partialPdf = await exportFile(partialJob, trader);
  await save('unpriced.pdf', partialPdf);
  const remainder = await receive(partialOrder, 6, 40);
  await approve(remainder, approvalDetails());
  const remainderJob = await api(voucherPath(remainder), { token: trader });
  assert.notEqual(remainderJob.id, partialJob.id);
  assert.equal(await hooks.jobCount(remainder.id, 'receipt_voucher'), 1);

  const multipageOrder = await createOrder('DOCUMENT-MULTIPAGE', 32, 1);
  const many = await receive(multipageOrder, 1, 40);
  await approve(many, approvalDetails({ customerNotes: 'ملاحظات الاستلام للعميل فقط', shippingMark: 'MULTIPAGE-PRINT' }));
  const multipageJob = await waitFor(await api(voucherPath(many), { token: trader }));
  await save('multipage.pdf', await exportFile(multipageJob, trader));
  const expanded = await workbook(await createExport('approved_receipt', { receiptId: many.id }), 'expanded.xlsx');
  assert.equal(expanded.pageSetup.printArea, 'A1:R42');
  assert.equal(expanded.pageSetup.printTitlesRow, '9:9');
  assert.equal(expanded.getCell('B41').master.address, 'B10');
  assert.equal(expanded.getCell('F44').master.address, 'A43');
  assert.equal(expanded.getCell('L42').value.result, 1280);
  assert.equal(expanded.getCell('J42').value.formula, 'SUM(J10:J41)');

  const historical = await hooks.historical();
  assert.ok(historical.id);
  await api(voucherPath(historical), { token: trader, status: 404 });
  await createExport('receipt_voucher', { receiptId: historical.id }, trader, 404);
  assert.equal(await hooks.jobCount(historical.id, 'receipt_voucher'), 0);
}

module.exports = { checkReceiptDocuments };
