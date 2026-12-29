const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { Workbook } = require('exceljs');

async function pdfText(bytes) {
  const { getDocument } = await import('pdfjs-dist/legacy/build/pdf.mjs');
  const task = getDocument({ data: Uint8Array.from(bytes), useSystemFonts: false, verbosity: 0 });
  try {
    const doc = await task.promise;
    const text = [];
    for (let index = 1; index <= doc.numPages; index++) {
      const page = await doc.getPage(index);
      text.push(...(await page.getTextContent()).items.map(item => item.str));
    }
    return text.join(' ');
  } finally { await task.destroy(); }
}

async function checkCustomerDocuments(api, fixture, result, mail) {
  const { warehouse, unassigned, product, customer } = fixture;
  const { receipt, measured, rows, owner, worker, approval, snapshot } = result;
  const root = '/warehouses/' + warehouse + '/receipts/';
  const status = (path, token = owner) => api(path, { token });
  const post = (path, json, expected = 200, token = owner) => api(path, { token, json, status: expected });
  const email = root + receipt.id + '/email';
  const manual = root + receipt.id + '/whatsapp/manual';
  async function getFile(job, token = owner) {
    for (let i = 0; i < 360; i++) {
      const current = await status('/exports/' + job.id, token);
      if (current.status === 'completed') return api('/exports/' + job.id + '/file', { token, binary: true });
      assert.notEqual(current.status, 'failed', 'document generation failed');
      await delay(250);
    }
    throw new Error('Timed out generating the receipt document');
  }
  const voucher = id => status('/exports/receipt-voucher/' + id + '?warehouseId=' + warehouse);
  assert.equal(snapshot.lines[0].receiptLineId, rows[0]);
  assert.equal(snapshot.lines[0].cbmBasis, 'row_total');
  assert.equal(snapshot.lines[1].customerNote, 'Handle upright');
  assert.equal(snapshot.lines[1].description, 'Spare parts');
  assert.equal('observation' in snapshot.lines[0], false);
  assert.equal('deliveryGoods' in snapshot.lines[0], false);
  const job = await voucher(receipt.id);
  const pdf = await getFile(job);
  const text = await pdfText(pdf);
  for (const label of [receipt.receiptNo, 'Approved appliances', 'Keep dry', 'Spare parts', 'Handle upright',
    '20', '22', '3.320000', '0.804000', '4.124000', 'USD 10.0000', 'USD 41.24']) assert.ok(text.includes(label), label);
  assert.ok(text.indexOf('Keep dry') < text.indexOf('Handle upright'));
  assert.ok(!text.includes('Catalog verified') && !text.includes('Verify the second row'));
  const bookJob = await post('/exports', { warehouseId: warehouse, kind: 'approved_receipt', filters: { receiptId: receipt.id } }, 201);
  const book = new Workbook();
  await book.xlsx.load(await getFile(bookJob));
  const sheet = book.getWorksheet(1);
  assert.deepEqual(['G10','J10','G11','J11'].map(cell => sheet.getCell(cell).value), ['Approved appliances',20,'Spare parts',2]);
  assert.equal(sheet.getCell('I10').value, 'Steel');
  assert.deepEqual(['P10','P11','P14'].map(cell => sheet.getCell(cell).value.result), [3.32,0.804,4.124]);

  const workbookRequest = { warehouseId: warehouse, kind: 'customer_delivery_excel', filters: { receiptId: receipt.id } };
  await post('/exports', workbookRequest, 403, worker);
  await post('/exports', { ...workbookRequest, warehouseId: unassigned }, 403);
  await post('/exports', { ...workbookRequest, filters: { receiptId: measured.id } }, 404);
  const [deliveryJob, retry] = await Promise.all([1, 2].map(() => post('/exports', workbookRequest, 201)));
  assert.equal(deliveryJob.id, retry.id);
  const assignedTrader = (await api('/auth/login', { json: { phone: '0002', password: fixture.password }, status: 201 })).accessToken;
  assert.equal((await post('/exports', workbookRequest, 201, assignedTrader)).id, deliveryJob.id);
  const deliveryBook = new Workbook();
  await deliveryBook.xlsx.load(await getFile(deliveryJob, assignedTrader));
  const delivery = deliveryBook.getWorksheet('Customer Delivery');
  assert.equal(delivery.getCell('D4').value, receipt.receiptNo);
  assert.equal(delivery.getCell('D6').value.result, 22);
  assert.equal(delivery.getCell('J6').value.result, 4.124);
  assert.equal(delivery.getCell('G11').value, 'Spare parts\nHandle upright');
  assert.equal(delivery.getCell('M10').value, null);
  assert.equal(delivery.getCell('N10').value, null);
  assert.equal(delivery.getCell('R10').value, null);
  assert.equal(delivery.getImages().length, 2);
  assert.deepEqual(delivery.getImages().map(image => image.range.tl.nativeRow), [9, 10]);

  async function bulkSheet(filters) {
    const job = await post('/exports', { warehouseId: warehouse, kind: 'bulk_customer_deliveries', filters }, 201);
    const book = new Workbook();
    const bytes = await getFile(job);
    if (filters.status === 'approved' && process.env.BULK_EXPORT_PILOT_OUTPUT) {
      await require('node:fs/promises').writeFile(process.env.BULK_EXPORT_PILOT_OUTPUT, bytes);
    }
    await book.xlsx.load(bytes);
    assert.equal(book.worksheets.length, 1);
    const sheet = book.worksheets[0];
    assert.match(sheet.getCell('C19').text, /Photo/);
    return sheet;
  }
  const both = await bulkSheet({});
  assert.equal(both.getCell('J24').value.result, 25);
  assert.equal(both.getCell('P24').value.result, 4.324);
  const approvedOnly = await bulkSheet({ status: 'approved', customerId: customer, from: '2026-12-27', to: '2026-12-27' });
  assert.equal(approvedOnly.getCell('J22').value.result, 22);
  assert.equal(approvedOnly.getCell('P22').value.result, 4.124);
  assert.equal(approvedOnly.getCell('M20').value, null);
  assert.equal(approvedOnly.getImages().length, 2);
  assert.match(approvedOnly.getCell('B20').text, new RegExp(receipt.receiptNo));
  const empty = await bulkSheet({ from: '2030-01-01' });
  assert.match(empty.getCell('G20').text, /No matching/);
  await post('/exports', { warehouseId: unassigned, kind: 'bulk_customer_deliveries', filters: {} }, 403);
  await post('/exports', { warehouseId: warehouse, kind: 'bulk_customer_deliveries', filters: {status:'invalid'} }, 400);

  const attempt = { recipient: approval.customerEmail };
  assert.equal((await status(email)).status, 'not_requested');
  const before = await status(manual);
  assert.equal(before.status, 'not_confirmed');
  assert.equal(before.documentJobId, job.id);
  await api(email + '/send', { token: worker, json: attempt, status: 403 });
  await api(manual, { token: worker, status: 403 });
  await api(manual.replace(warehouse, unassigned), { token: owner, status: 404 });
  mail.enable();
  await post(email + '/send', { recipient: 'other@example.test' }, 409);
  mail.rejectNext();
  await Promise.all([1,2].map(() => post(email + '/send', attempt)));
  await mail.sweep();
  assert.equal((await status(email)).status, 'failed');
  assert.equal((await post(email + '/send', attempt)).status, 'failed');
  await post(email, { recipient: 'other@example.test' }, 409);
  await post(email, attempt);
  await mail.sweep();
  assert.equal((await status(email)).status, 'accepted');
  assert.equal(mail.sent.length, 1);
  assert.deepEqual(mail.sent[0].bytes, pdf);
  await mail.event('email.delivered', mail.sent[0].id);
  assert.equal((await status(email)).status, 'delivered');
  assert.equal((await status(manual)).status, 'not_confirmed');
  await post(manual, { recipient: before.recipient, confirmed: false }, 400);
  await post(manual, { recipient: '+12025550165', confirmed: true }, 409);
  const confirmations = await Promise.all([1,2].map(() => post(manual, { recipient: before.recipient, confirmed: true })));
  assert.deepEqual(confirmations[0], confirmations[1]);
  assert.equal(confirmations[0].status, 'staff_confirmed');
  assert.equal((await voucher(receipt.id)).id, job.id);
  assert.equal((await status('/stock?warehouseId=' + warehouse + '&customerId=' + customer)).balances[0].cartons, 0);

  const path = '/warehouses/' + warehouse + '/receipt-reviews/' + measured.reviewId;
  let revision = 1;
  async function change(action, fields, expected = 200) {
    const ack = await post(path + '/' + action, { expectedRevision: revision, clientOperationId: randomUUID(), ...fields }, expected);
    if (expected === 200) revision = ack.revision;
    return ack;
  }
  await change('confirm-customer', { customerId: customer });
  for (const line of measured.lines) await change('identify', { receiptLineId: line.id, productId: product, disposition: 'accepted', note: 'Checked' });
  const unpriced = { customerName: 'New example', pricing: { decision: 'unpriced' } };
  assert.equal((await change('approve', { approval: { ...unpriced, pricing: approval.pricing } }, 409)).code, 'APPROVAL_CBM_REQUIRED');
  await change('approve', { approval: unpriced });
  const blank = await status(path + '/approval');
  assert.equal(blank.totals.cbm, null);
  assert.deepEqual(blank.pricing, { decision: 'unpriced', currency: null, ratePerCbm: null, totalCost: null });
  const partialJob = await post('/exports', { ...workbookRequest, filters: { receiptId: measured.id } }, 201);
  const partialBook = new Workbook();
  await partialBook.xlsx.load(await getFile(partialJob));
  const partial = partialBook.getWorksheet('Customer Delivery');
  assert.equal(partial.getCell('D6').value.result, 3);
  assert.equal(partial.getCell('J6').value.result, 0.2);
  assert.equal(partial.getCell('P6').value.result, 7);
  assert.equal(partial.getCell('P11').value, null);
  assert.equal(partial.getCell('R11').value, null);
  assert.match(partial.getCell('A7').text, /Rows without CBM: 1. Rows without weight: 1/);
  const blankText = await pdfText(await getFile(await voucher(measured.id)));
  assert.ok(blankText.includes('CBM Cost') && blankText.includes('Total Cost') && !blankText.includes('USD'));
  await post(root + measured.id + '/email/send', attempt, 409);
  await post(root + measured.id + '/whatsapp/manual', { recipient: before.recipient, confirmed: true }, 409);
  if (fixture.previousApproval) {
    const { verifyPreviousApproval } = require('./customer-delivery-upgrade.cjs');
    const previous = await verifyPreviousApproval(api, fixture.previousApproval, fixture.password);
    assert.ok((await pdfText(await getFile(previous.job, previous.token))).includes('Historical appliances'));
    console.log('PASS populated 0050 saved operation replay, immutable snapshot equality and historical PDF generation');
  }
  console.log('PASS Customer Delivery Excel job reuse, warehouse and role scope, catalog photos, row notes, 22-carton totals and partial measurements');
  console.log('PASS approved PDF and XLSX contents, optional pricing, reviewed recipients, explicit email and staff-confirmed WhatsApp');
}
module.exports = { checkCustomerDocuments };
