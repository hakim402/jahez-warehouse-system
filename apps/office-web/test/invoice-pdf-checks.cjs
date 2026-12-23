const assert = require('node:assert/strict');

const mime = 'application/pdf';
const layout = `<style>
  @page { size: A4; margin: 18mm; }
  body { font: 12px Arial, sans-serif; }
  h1 { font-size: 18px; }
  table { border-collapse: collapse; width: 100%; table-layout: fixed; }
  th, td { padding: 6px 7px; border: 1px solid #ddd; text-align: center; }
  th:first-child, td:first-child { width: 30%; text-align: start; }
  .new-page { break-before: page; }
</style>`;
const table = (headers, rows) =>
  '<table><thead><tr>' + headers.map(value => '<th>' + value + '</th>').join('') + '</tr></thead><tbody>' +
  rows.map(row => '<tr>' + row.map(value => '<td>' + value + '</td>').join('') + '</tr>').join('') + '</tbody></table>';

async function invoicePdfs(launch) {
  const browser = await launch({
    executablePath: process.env.CHROME_EXECUTABLE || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    headless: true, args: ['--no-sandbox', '--disable-background-networking', '--disable-component-update'],
  });
  try {
    const page = await browser.newPage();
    const print = async html => {
      await page.setContent('<meta charset="utf-8">' + layout + html);
      return Buffer.from(await page.pdf({ preferCSSPageSize: true }));
    };
    const single = await print('<h1>Synthetic purchase invoice</h1><p>Supplier: Test Supplier</p><p>Currency: CNY</p>' +
      '<p>Invoice date: 2026-01-10</p><p>Delivery date: 2026-01-20</p><p>Deposit date: 2026-10-20</p>' +
      table(['Product description', 'Qty per carton', 'Total pieces', 'Unit price', 'Amount'],
        [['Valve A', '40', '400', '16.98', '6,792.00']]) +
      '<p>Invoice total: 6,792.00</p><p>Deposit: 2,000.00</p><p>Freight: 150.00</p><p>Balance due: 4,942.00</p>');
    const headers = ['产品描述', '箱数', '装箱数', '总数量', '单价', '总金额'];
    const multi = await print('<h1>合成订单</h1><p>币种: CNY</p><p>开票日期: 2026-01-10</p>' +
      table(headers, [['Valve B', '3', '10', '30', '2.50', '75.00']]) +
      '<p>Page 1 of 2</p><div class="new-page">' +
      table(headers, [['Valve C<br>Chrome finish', '2', '20', '40', '2.50', '100.00'],
        ['总计', '5', '', '70', '', '175.00']]) + '<p>Page 2 of 2</p></div>');
    const missingHeader = await print('<h1>Synthetic searchable document</h1><p>These paragraphs contain no invoice table.</p>');
    await page.setContent('<canvas width="300" height="100"></canvas>');
    const raster = await page.$eval('canvas', canvas => {
      const paint = canvas.getContext('2d');
      paint.font = '20px Arial';
      paint.fillText('Synthetic scan only', 10, 30);
      return canvas.toDataURL();
    });
    const scan = await print('<img src="' + raster + '" alt="">');
    return { single, multi, missingHeader, scan };
  } finally {
    await browser.close();
  }
}

async function checkInvoicePdf(api, fixture, token, importInvoice, launch) {
  const { product, supplier, customer } = fixture;
  const { single, multi, missingHeader, scan } = await invoicePdfs(launch);
  const complete = async (item, fields) => api(item.path, { token, method: 'PATCH', json: {
    lines: item.draft.draft.lines.map(() => ({ productId: product })),
    review: { supplierId: supplier, customerId: customer, ...fields },
  } });

  const one = await importInvoice('orders', token, single, mime, 'synthetic-purchase.pdf', 'pdf_text');
  const first = one.draft.draft.lines[0];
  assert.equal(one.draft.draft.header.supplierName.value, 'Test Supplier');
  assert.equal(first.cartons.source, 'xlsx_inferred');
  assert.deepEqual([first.cartons.value, first.qtyPerCarton.value, first.sourceTotalUnits.value], [10, 40, 400]);
  assert.ok(one.draft.unreviewedFields.includes('lines[0].cartons'));
  assert.deepEqual(one.draft.reconciliation.issues.map(issue => issue.code), ['delivery_before_deposit']);
  assert.deepEqual(one.draft.reconciliation.calculated, {
    totalAmount: '6792.00', deposit: '2000.00', freight: '150.00', balance: '4942.00', lineAmounts: ['6792.00'],
  });
  await complete(one, {});
  const commit = (item, status) => api(item.path + '/commit', { token, method: 'POST', status });
  await commit(one, 409);
  await complete(one, { reviewedFields: one.draft.unreviewedFields });
  assert.equal((await commit(one, 409)).code, 'INVOICE_RECONCILIATION_REQUIRED');
  await complete(one, { reconciliationKey: one.draft.reconciliation.reviewKey });
  const committed = await commit(one, 201);
  const order = await api('/orders/' + committed.orderId, { token });
  assert.deepEqual([order.totalAmount, order.deposit, order.expectedDate, order.lines[0].qty], [6792, 2000, '2026-01-20', 400]);
  assert.equal((await commit(one, 201)).orderId, committed.orderId);

  const many = await importInvoice('orders', token, multi, mime, 'synthetic-two-pages.pdf', 'pdf_text');
  assert.deepEqual(many.draft.draft.lines.map(line => [line.description.value, line.cartons.value, line.qtyPerCarton.value]),
    [['Valve B', 3, 10], ['Valve C Chrome finish', 2, 20]]);
  assert.deepEqual(many.draft.reconciliation.source.lineAmounts, [75, 100]);
  assert.equal(many.draft.reconciliation.source.totalAmount, 175);
  assert.equal(many.draft.reconciliation.calculated.balance, '175.00');
  assert.deepEqual(many.draft.reconciliation.issues.map(issue => issue.code), ['missing_deposit', 'missing_delivery_date']);
  await complete(many, { reviewedFields: many.draft.unreviewedFields, reconciliationKey: many.draft.reconciliation.reviewKey });
  const multiOrder = await api('/orders/' + (await commit(many, 201)).orderId, { token });
  assert.equal(multiOrder.totalAmount, 175);

  const failed = await importInvoice('orders', token, missingHeader, mime, 'synthetic-unsupported.pdf', null);
  assert.match(failed.draft.error, /enter the order manually/);
  await commit(failed, 400);
  await importInvoice('orders', token, scan, mime, 'synthetic-paper-scan.pdf', 'sample');
  console.log('PASS searchable PDF imports: single and multipage tables, carton inference, payment and date checks, order replay, private original and manual/scan fallback.');
}

module.exports = { checkInvoicePdf, invoicePdfs };
