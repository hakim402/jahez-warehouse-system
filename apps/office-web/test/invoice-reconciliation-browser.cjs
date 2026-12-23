const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');

async function checkInvoiceReconciliationBrowser(api, fixture, { owner }, browser, Workbook) {
  const { warehouse, supplier, customer, product } = fixture;
  const { page, pageFor, path, present, click } = browser;
  const token = owner.accessToken;
  const workbook = new Workbook();
  workbook.addWorksheet('Invoice').addRows([
    ['Invoice date', '2026-01-10', 'Currency', 'CNY'],
    ['Delivery date', '2026-01-20', 'Deposit date', '2026-10-20'],
    ['Product', 'Cartons', 'Units per carton', 'Unit price', 'Amount'],
    ['Fixture', 10, 40, 16.98, 6792],
    ['Total', 6792], ['Deposit', 2000], ['Freight', 150], ['Balance due', 4942],
  ]);
  const form = new FormData();
  form.set('uploadId', randomUUID());
  form.set('purpose', 'invoice_source');
  form.set('file', new Blob([await workbook.xlsx.writeBuffer()], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }), 'synthetic-reconciliation.xlsx');
  const file = await api('/files?warehouseId=' + warehouse, { token, form, status: 201 });
  const item = await api('/orders/extract', { token, status: 201, json: { warehouseId: warehouse, fileId: file.id } });
  const importPath = '/imports/' + item.id;
  let draft;
  for (let attempt = 0; attempt < 60; attempt++) {
    draft = await api(importPath, { token });
    if (draft.status === 'draft' || draft.status === 'failed') break;
    await delay(250);
  }
  assert.equal(draft.status, 'draft');
  await api(importPath, { token, method: 'PATCH', json: {
    lines: [{ productId: product }], review: { supplierId: supplier, customerId: customer },
  } });

  const detail = importPath + '?warehouseId=' + warehouse;
  const panel = 'section[aria-labelledby="invoice-reconciliation"]';
  await path(page, detail);
  await present(page, 'Invoice reconciliation', panel);
  await present(page, 'The expected delivery date is before the deposit date.', panel);
  assert.deepEqual(await page.$$eval(panel + ' tbody tr:first-child td', cells => cells.map(cell => cell.textContent)), ['6,792.00', '6,792.00']);
  const inputFor = async label => {
    const inputId = await page.$$eval('main label', (labels, name) => labels.find(item => item.textContent === name)?.htmlFor, label);
    assert.ok(inputId);
    return 'input[id="' + inputId + '"]';
  };
  await page.$eval(await inputFor('Expected delivery date'), input => {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, '2026-10-21');
    input.dispatchEvent(new Event('input', { bubbles: true }));
    input.dispatchEvent(new Event('change', { bubbles: true }));
  });
  await page.locator(await inputFor('Freight')).fill('151');
  await present(page, '4,943', panel);
  await present(page, 'The invoice or reviewed balance differs from the calculated balance.', panel);
  assert.equal(await page.$eval(panel, node => node.textContent.includes('The expected delivery date is before the deposit date.')), false);
  assert.ok(await page.$$eval('main button', buttons => buttons.find(button => button.textContent === 'Create draft order')?.disabled));
  await page.click(panel + ' input[type="checkbox"]');
  await click(page, 'Save review', 'main button');
  await present(page, 'Review saved.');
  assert.deepEqual(await page.$$eval(panel + ' tbody tr:last-child td', cells => cells.map(cell => cell.textContent)), ['4,942.00', '4,943.00']);

  for (const [locale, heading] of [['ar', 'مطابقة الفاتورة'], ['zh-Hans', '发票对账']]) {
    const narrow = await pageFor(owner, locale, true);
    await narrow.setViewport({ width: 320, height: 850 });
    await path(narrow, detail);
    await present(narrow, heading, panel);
    assert.equal(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
    await narrow.close();
  }

  await click(page, 'Create draft order', 'main button');
  await page.waitForFunction(() => location.pathname.startsWith('/orders/'));
  const created = await api(new URL(page.url()).pathname, { token });
  assert.deepEqual([created.totalAmount, created.expectedDate, created.deposit], [6792, '2026-10-21', 2000]);
  console.log('PASS Chrome invoice reconciliation: source/calculated totals, live warnings, save and acknowledgment, draft order and narrow RTL/Chinese.');
}

module.exports = { checkInvoiceReconciliationBrowser };
