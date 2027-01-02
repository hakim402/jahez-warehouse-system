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
  const text = (await (await pdf.getPage(1)).getTextContent()).items.map(item => item.str).join(' ');
  assert.ok(text.includes('采购订单') && text.includes('供应商'), 'Chinese template labels must survive PDF conversion');
  assert.ok(text.includes('Purchase Order') && text.includes('440.00'), 'Order heading and amount must survive PDF conversion');
  await pdfTask.destroy();
  if (process.env.OFFICE_BROWSER_ARTIFACTS) await writeFile(join(process.env.OFFICE_BROWSER_ARTIFACTS, 'verified-purchase-order.pdf'), bytes);
  await click(page, 'Preview PDF');
  await page.waitForSelector('[role=dialog] iframe[src^="blob:"]');
  await present(page, 'Purchase order PDF', '[role=dialog]');
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => document.activeElement?.textContent.trim() === 'Preview PDF');
  await click(page, 'Share on WhatsApp');
  const link = '[role=dialog] a[href^="https://wa.me/"]';
  await page.waitForSelector(link);
  assert.equal(new URL(await page.$eval(link, el => el.href)).pathname, '/12025550192');
  assert.equal(await page.$eval(link, el => el.textContent.trim()), 'Download PDF & Open WhatsApp');
  await page.keyboard.press('Escape');
  assert.equal(mail.sent.length, 0, 'Preview and WhatsApp must not send email');
  await click(page, 'Email purchase order');
  assert.equal(await page.$eval('[role=dialog] input[type=email]', el => el.value), 'order-pdf@example.test');
  await click(page, 'Queue email', '[role=dialog] button');
  await page.waitForSelector('[role=dialog]', { hidden: true });
  await mail.sweep();
  assert.equal(mail.sent.length, 1);
  assert.equal(mail.sent[0].kind, 'purchase_order_pdf');
  assert.deepEqual(mail.sent[0].bytes, bytes);
  await path(page, route);
  await present(page, 'Accepted by email provider');
  await capture(page, 'order-pdf-sharing-desktop', true);
  for (const language of ['en', 'ar', 'zh-Hans']) {
    const phone = await pageFor(trader, language, true);
    await phone.evaluateOnNewDocument(() => {
      Object.defineProperty(navigator, 'canShare', { value: () => true });
      Object.defineProperty(navigator, 'share', { value: async ({ files }) => {
        const file = files[0];
        window.orderPdfShared = [file.name, file.type, [...new Uint8Array(await file.arrayBuffer())]];
      } });
    });
    await path(phone, route);
    await present(phone, order.orderNo, 'h1');
    const labels = {
      en: ['Share on WhatsApp', 'Share PDF'],
      ar: ['مشاركة عبر واتساب', 'مشاركة PDF'],
      'zh-Hans': ['通过 WhatsApp 分享', '分享 PDF'],
    }[language];
    await present(phone, labels[0]);
    assert.ok(await phone.evaluate(() => document.documentElement.scrollWidth <= innerWidth), language);
    await capture(phone, 'order-pdf-sharing-narrow-' + language, true);
    await click(phone, labels[0]);
    await click(phone, labels[1], '[role=dialog] button');
    await phone.waitForFunction(() => Boolean(window.orderPdfShared));
    const shared = await phone.evaluate(() => window.orderPdfShared);
    assert.deepEqual(shared.slice(0, 2), [job.fileName, 'application/pdf']);
    assert.deepEqual(Buffer.from(shared[2]), bytes);
    await phone.browserContext().close();
  }
  console.log('PASS purchase-order PDF browser: generate, preview/focus, supplier WhatsApp, explicit email with exact PDF, no incidental sends, EN/AR/ZH narrow/native sharing.');
}

module.exports = { checkPurchaseOrderDocuments };
