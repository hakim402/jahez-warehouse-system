const assert = require('node:assert/strict');
const { setTimeout: delay } = require('node:timers/promises');
const { createRequire } = require('node:module');
const { resolve, join } = require('node:path');
const { pathToFileURL } = require('node:url');
const { writeFile } = require('node:fs/promises');

async function checkPurchaseOrderDocuments(api, fixture, accounts, browser, mail) {
  const { trader } = accounts;
  const { warehouse, supplier, customer, product } = fixture;
  const { page, pageFor, path, click, present, capture, requests } = browser;
  const token = trader.accessToken;
  await api('/parties/' + supplier, { token, method: 'PATCH',
    json: { email: 'supplier-pdf@example.test', defaultWhatsAppNumber: '+12025550191' } });
  await api('/parties/' + customer, { token, method: 'PATCH',
    json: { email: 'order-pdf@example.test', defaultWhatsAppNumber: '+12025550192' } });
  const order = await api('/orders', { token, status: 201, json: {
    warehouseId: warehouse, supplierId: supplier, customerId: customer,
    orderDate: '2027-01-02', currency: 'USD',
    lines: [{ productId: product, cartons: 10, qtyPerCarton: 2, unitPrice: '22.00' }],
  } });
  await api('/orders/' + order.id + '/confirm', { token, method: 'POST' });
  const route = '/orders/' + order.id + '?warehouseId=' + warehouse;
  await path(page, route);
  await present(page, order.orderNo, 'h1');
  await present(page, 'Generate PDF');
  assert.equal(requests.commands.filter(row => row.body.kind === 'purchase_order_pdf').length, 0);
  assert.equal(mail.sent.length, 0);
  await click(page, 'Purchase Order Excel');
  await present(page, 'Download Excel');
  await click(page, 'Generate PDF');
  let job;
  const deadline = Date.now() + 120_000;
  while (Date.now() < deadline) {
    job = (await api('/exports?warehouseId=' + warehouse, { token })).exports.find(item =>
      item.kind === 'purchase_order_pdf' && item.filters.orderId === order.id);
    if (job?.status === 'completed') break;
    assert.notEqual(job?.status, 'failed', 'PDF generation must complete');
    await delay(200);
  }
  assert.equal(job?.status, 'completed');
  await present(page, 'Preview PDF');
  assert.deepEqual(requests.commands.filter(row => row.body.kind === 'purchase_order_pdf').map(row => row.body.filters), [{ orderId: order.id }]);
  const bytes = await api('/exports/' + job.id + '/file', { token, binary: true });
  assert.equal(bytes.subarray(0, 5).toString(), '%PDF-');
  const fromServer = createRequire(resolve(__dirname, '../../server/package.json'));
  const { getDocument } = await import(pathToFileURL(fromServer.resolve('pdfjs-dist/legacy/build/pdf.mjs')).href);
  const pdfTask = getDocument({ data: new Uint8Array(bytes) });
  const pdf = await pdfTask.promise;
  const firstPage = await pdf.getPage(1);
  const viewport = firstPage.getViewport({ scale: 1 });
  assert.ok(viewport.width > viewport.height, 'Purchase-order PDF must be landscape');
  assert.equal(pdf.numPages, 1, 'A short order must fit on one landscape page');
  const text = (await firstPage.getTextContent()).items.map(item => item.str).join(' ');
  assert.ok(text.includes('采购订单') && text.includes('供应商'), 'Chinese template labels must survive PDF conversion');
  assert.ok(text.includes('Purchase Order') && text.includes('440.00'), 'Order heading and amount must survive PDF conversion');
  await pdfTask.destroy();
  if (process.env.OFFICE_BROWSER_ARTIFACTS) await writeFile(join(process.env.OFFICE_BROWSER_ARTIFACTS, 'verified-purchase-order.pdf'), bytes);
  await click(page, 'Preview PDF');
  await page.waitForSelector('[role=dialog] iframe[src^="blob:"]');
  assert.ok((await page.$eval('[role=dialog] iframe', el => el.src)).endsWith('#view=FitH&zoom=page-width'));
  assert.ok(await page.$eval('[role=dialog]', el => el.getBoundingClientRect().width > 1200), 'Landscape PDF preview must use the desktop width');
  await capture(page, 'order-pdf-preview-landscape', true);
  await present(page, 'Purchase order PDF', '[role=dialog]');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => document.activeElement?.textContent.trim() === 'Preview PDF');
  const link = 'a[href^="https://wa.me/"]';
  async function openChat(target, label = 'WhatsApp') {
    await target.waitForSelector(link);
    assert.equal(new URL(await target.$eval(link, el => el.href)).pathname, '/12025550192');
    // Capture navigation without contacting WhatsApp or a real recipient.
    await target.$eval(link, el => el.addEventListener('click', event => {
      event.preventDefault(); window.orderChat = el.href;
    }));
    const response = target.waitForResponse(result => result.url().endsWith('/exports/' + job.id + '/file'));
    await click(target, label, 'a');
    assert.deepEqual(Buffer.from(await (await response).buffer()), bytes);
    assert.equal(new URL(await target.evaluate(() => window.orderChat)).pathname, '/12025550192');
    assert.equal(await target.$('[role=dialog]'), null, 'Saved number opens chat directly');
  }
  await openChat(page);
  assert.equal(mail.sent.length, 0, 'Preview and WhatsApp must not send email');
  await click(page, 'Email order');
  assert.equal(await page.$eval('[role=dialog] input[type=email]', el => el.value), 'order-pdf@example.test');
  await click(page, 'Queue email', '[role=dialog] button');
  await page.waitForSelector('[role=dialog]', { hidden: true });
  await mail.sweep();
  assert.equal(mail.sent.length, 1);
  assert.equal(mail.sent[0].kind, 'purchase_order_pdf');
  assert.deepEqual(mail.sent[0].bytes, bytes);
  await path(page, route);
  await present(page, 'Accepted by email provider');
  assert.ok(await page.evaluate(() => {
    const items = document.getElementById('order-lines').closest('section').getBoundingClientRect();
    const documents = document.getElementById('order-documents').closest('section').getBoundingClientRect();
    return Math.abs(items.width - documents.width) < 1 && items.top > documents.bottom;
  }), 'Line items and document toolbar must use the same full content width');
  await capture(page, 'order-pdf-sharing-desktop', true);
  for (const language of ['en', 'ar', 'zh-Hans']) {
    const phone = await pageFor(trader, language, true);
    await path(phone, route);
    await present(phone, order.orderNo, 'h1');
    const label = language === 'ar' ? 'واتساب' : 'WhatsApp';
    await present(phone, label);
    assert.ok(await phone.evaluate(() => document.documentElement.scrollWidth <= innerWidth), language);
    await capture(phone, 'order-pdf-sharing-narrow-' + language, true);
    await openChat(phone, label);
    await phone.browserContext().close();
  }
  await page.click('button[aria-label="Regenerate PDF"]');
  let regenerated;
  const regenerateDeadline = Date.now() + 120_000;
  while (Date.now() < regenerateDeadline) {
    regenerated = (await api('/exports?warehouseId=' + warehouse, { token })).exports.find(item =>
      item.kind === 'purchase_order_pdf' && item.filters.orderId === order.id);
    if (regenerated?.id !== job.id && regenerated?.status === 'completed') break;
    await delay(200);
  }
  assert.notEqual(regenerated?.id, job.id);
  assert.equal(regenerated?.status, 'completed');
  await present(page, 'Preview PDF');
  assert.equal(requests.commands.filter(row => row.body.kind === 'purchase_order_pdf').length, 2,
    'Existing PDFs can be regenerated explicitly without altering historical documents');
  assert.equal(mail.sent.length, 1, 'Regeneration must not send email');
  await api('/parties/' + customer, { token, method: 'PATCH', json: { email: null, defaultWhatsAppNumber: null } });
  await path(page, route);
  await present(page, 'Preview PDF');
  await page.evaluate(() => { window.open = url => { window.manualOrderChat = url; return null; }; });
  await click(page, 'WhatsApp');
  await page.waitForSelector('[role=dialog] input[type=tel]');
  await capture(page, 'order-missing-whatsapp-input', true);
  await click(page, 'Download PDF & Open WhatsApp', '[role=dialog] button');
  assert.equal(await page.evaluate(() => Boolean(window.manualOrderChat)), false, 'Empty number cannot open chat');
  await page.type('[role=dialog] input[type=tel]', '+1 (202) 555-0194');
  await click(page, 'Download PDF & Open WhatsApp', '[role=dialog] button');
  await page.waitForSelector('[role=dialog]', { hidden: true });
  assert.equal(new URL(await page.evaluate(() => window.manualOrderChat)).pathname, '/12025550194');
  assert.equal(mail.sent.length, 1, 'WhatsApp must not queue email');
  await click(page, 'Email order');
  const emailInput = '[role=dialog] input[type=email]';
  assert.equal(await page.$eval(emailInput, el => el.readOnly), false);
  assert.equal(await page.$eval(emailInput, el => el.value), '');
  await capture(page, 'order-missing-email-input', true);
  await page.type(emailInput, 'one-off@example.test');
  await click(page, 'Queue email', '[role=dialog] button');
  await page.waitForSelector('[role=dialog]', { hidden: true });
  await mail.sweep();
  assert.equal(mail.sent.length, 2);
  assert.equal(mail.sent[1].to, 'one-off@example.test');
  const deliveryPath = '/warehouses/' + warehouse + '/orders/' + order.id + '/workbooks/' + regenerated.id + '/email';
  await api(deliveryPath, { token, status: 200, json: { recipient: 'one-off@example.test' } });
  await api(deliveryPath, { token, status: 409, json: { recipient: 'other@example.test' } });
  await mail.sweep();
  assert.equal(mail.sent.length, 2, 'Same recipient retries cannot duplicate email');
  const parties = await api('/parties', { token });
  const savedCustomer = parties.find(party => party.id === customer);
  assert.equal(savedCustomer.email, null);
  assert.equal(savedCustomer.defaultWhatsAppNumber, null);
  console.log('PASS purchase-order PDF browser: generate, preview/focus, direct customer WhatsApp with PDF download, missing contact inputs, one-off email locking, unchanged contacts, no incidental sends, EN/AR/ZH narrow layouts.');
}

module.exports = { checkPurchaseOrderDocuments };
