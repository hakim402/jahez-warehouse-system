const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { setTimeout: delay } = require('node:timers/promises');
const { approvalDetails } = require('../../server/test/receipt-approval-fixture.cjs');

async function checkReceiptDocumentsBrowser(api, fixture, accounts, browser, Workbook, whatsapp, pool) {
  const { warehouse, supplier, customer, product } = fixture;
  const { owner, trader, worker, otherTrader } = accounts;
  const { page, pageFor, path, present, click, capture, requests } = browser;
  const scope = '?warehouseId=' + warehouse;
  const root = '/warehouses/' + warehouse;
  const location = receipt => '/review-queue/' + receipt.reviewId + scope + '&tab=approval';
  const exportFile = (job, token, status = 200) => api('/exports/' + job.id + '/file', { token, status, binary: true });
  const wait = async (read, ready, label) => {
    const deadline = Date.now() + 45_000;
    do {
      const value = await read();
      if (ready(value)) return value;
      await delay(150);
    } while (Date.now() < deadline);
    throw new Error(label + ' timed out');
  };
  async function approve(name, count, cartons, unitsPerCarton, details, failVoucher = false) {
    const order = await api('/orders', { status: 201, token: trader.accessToken, json: {
      warehouseId: warehouse, supplierId: supplier, customerId: customer,
      lines: Array.from({ length: count }, (_, index) => ({
        productId: product, brand: name, size: 'Size ' + (index + 1), cartons: 10, qtyPerCarton: 40,
        lengthCm: 50, widthCm: 40, heightCm: 30, cbm: 0.6, weight: 20,
      })),
    } });
    await api('/orders/' + order.id + '/confirm', { method: 'POST', token: trader.accessToken });
    const receipt = await api('/receipts/confirm', { token: worker.accessToken, json: {
      warehouseId: warehouse, orderId: order.id, clientOperationId: randomUUID(),
      lines: order.lines.map(line => ({
        orderLineId: line.id, cartons, unitsPerCarton, lengthCm: 50, widthCm: 40, heightCm: 30, weightKg: cartons * 2,
      })),
    } });
    const reviewPath = root + '/receipt-reviews/' + receipt.reviewId;
    const review = await api(reviewPath, { token: owner.accessToken });
    let revision = review.revision;
    for (const issue of review.issues) {
      const result = await api(reviewPath + '/resolve', { token: owner.accessToken, json: {
        issueId: issue.id, expectedRevision: revision, clientOperationId: randomUUID(), note: 'Synthetic issue response',
      } });
      revision = result.revision;
    }
    if (failVoucher) whatsapp.failVoucher(receipt.id);
    await api(reviewPath + '/approve', { token: owner.accessToken, json: {
      expectedRevision: revision, clientOperationId: randomUUID(), approval: approvalDetails(details),
    } });
    return { order, receipt };
  }

  const voucher = (receipt, status) => wait(
    () => api('/exports/receipt-voucher/' + receipt.id + scope, { token: trader.accessToken }),
    job => job.status === status, 'voucher ' + status,
  );
  const openPdf = async (target, job, label = 'Preview PDF') => {
    const response = target.waitForResponse(result => result.url().endsWith('/exports/' + job.id + '/file') && result.ok());
    await click(target, label);
    assert.match((await response).headers()['content-type'], /application\/pdf/);
    await target.waitForSelector('[role="dialog"] iframe[src^="blob:"]');
    assert.equal(await target.$eval('[role="dialog"] a[download]', node => node.download), job.fileName);
    assert.equal(await target.evaluate(() => document.querySelector('[role="dialog"]').contains(document.activeElement)), true);
    await target.keyboard.press('Escape');
    await target.waitForSelector('[role="dialog"]', { hidden: true });
    await target.waitForFunction(text => document.activeElement?.textContent.trim() === text, {}, label);
  };
  await api('/parties/' + supplier, { token: owner.accessToken, method: 'PATCH',
    json: { defaultWhatsAppNumber: '+12025550192', email: 'supplier@example.test' } });
  const { order, receipt } = await approve('STEP95-PRICED', 1, 16, 25, {
    whatsAppNumber: '+12025550187', customerNotes: 'Customer-facing note فقط',
    pricing: { decision: 'priced', currency: 'USD', ratePerCbm: '19.99' },
  }, true);
  const failed = await voucher(receipt, 'failed');
  await path(page, location(receipt));
  await present(page, 'The PDF could not be generated.');
  await capture(page, 'documents-failed-voucher');
  await click(page, 'Retry voucher generation');
  const pdf = await voucher(receipt, 'completed');
  assert.equal(pdf.id, failed.id);
  const emailPath = root + '/receipts/' + receipt.id + '/email';
  await pool.query(`UPDATE document_email_deliveries SET status = 'accepted', transport = 'hostinger',
    recipient = 'receipt@example.test', reason = NULL WHERE document_job_id = $1`, [pdf.id]);
  await path(page, location(receipt));
  await present(page, 'Accepted by Hostinger SMTP');
  assert.equal((await api(emailPath, { token: trader.accessToken })).status, 'accepted');
  assert.deepEqual(requests.commands.filter(entry => entry.body.kind === 'receipt_voucher').map(entry => entry.body.filters),
    [{ receiptId: receipt.id }]);
  await openPdf(page, pdf);
  const pdfBytes = await exportFile(pdf, trader.accessToken);
  assert.equal(pdfBytes.subarray(0, 5).toString(), '%PDF-');
  await exportFile(pdf, worker.accessToken, 403);
  await exportFile(pdf, otherTrader.accessToken, 404);
  await exportFile(pdf, undefined, 401);
  const pdfDownload = page.waitForResponse(result => result.url().endsWith('/exports/' + pdf.id + '/file') && result.ok());
  await click(page, 'Download PDF');
  await pdfDownload;
  requests.dropNext = '/exports/' + pdf.id + '/file';
  await click(page, 'Share on WhatsApp');
  await present(page, 'Could not download the file.', '[role=dialog]');
  const chatLink = '[role=dialog] a[href^="https://wa.me/"]';
  assert.equal(await page.$(chatLink), null);
  await click(page, 'Try again', '[role=dialog] button');
  await page.waitForSelector(chatLink);
  const chat = new URL(await page.$eval(chatLink, link => link.href));
  assert.equal(chat.pathname, '/12025550187');
  assert.match(chat.searchParams.get('text'), new RegExp(receipt.receiptNo));
  assert.ok(!chat.href.includes('blob:') && !chat.href.includes('/exports/'));
  await page.$eval(chatLink, link => { link.href = 'about:blank#jahez-whatsapp-test'; });
  await page.evaluate(() => {
    window.voucherDownload = new Promise(resolve => {
      document.addEventListener('click', async event => {
        const anchor = event.target.closest('a[download]');
        if (!anchor) return;
        event.preventDefault();
        const bytes = new Uint8Array(await (await fetch(anchor.href)).arrayBuffer());
        resolve([anchor.download, [...bytes]]);
      }, { capture: true });
    });
  });
  const chatTab = page.browser().waitForTarget(target => target.url() === 'about:blank#jahez-whatsapp-test');
  await click(page, 'Download PDF & Open WhatsApp', '[role=dialog] a');
  const [downloadName, downloadBytes] = await page.evaluate(() => window.voucherDownload);
  assert.equal(downloadName, pdf.fileName);
  assert.deepEqual(Buffer.from(downloadBytes), pdfBytes);
  await (await (await chatTab).page()).close();
  await page.keyboard.press('Escape');
  await page.waitForSelector('[role=dialog]', { hidden: true });
  await capture(page, 'documents-approved-delivery');

  const phone = await pageFor(owner, 'en', true);
  await phone.evaluateOnNewDocument(() => {
    Object.defineProperties(navigator, {
      canShare: { value: data => data.files.length === 1 && data.files[0].type === 'application/pdf' },
      share: { value: async ({ files: [file] }) => {
        const activated = navigator.userActivation.isActive;
        window.voucherShared = [file.name, file.type, activated, [...new Uint8Array(await file.arrayBuffer())]];
        if (window.shareFailure) throw new DOMException('Simulated share outcome', window.shareFailure);
      } },
    });
  });
  await path(phone, location(receipt));
  await click(phone, 'Share on WhatsApp');
  await phone.evaluate(() => { window.shareFailure = 'AbortError'; });
  await click(phone, 'Share PDF', '[role=dialog] button');
  await phone.waitForFunction(() => Boolean(window.voucherShared) && !document.querySelector('[role=dialog] button.button-primary').disabled);
  assert.equal(await phone.$('[role=dialog] [role=alert]'), null);
  await phone.evaluate(() => { window.shareFailure = 'NotAllowedError'; });
  await click(phone, 'Share PDF', '[role=dialog] button');
  await present(phone, 'Could not open the share sheet.', '[role=dialog]');
  await phone.evaluate(() => { window.shareFailure = undefined; });
  await click(phone, 'Share PDF', '[role=dialog] button');
  await phone.waitForSelector('[role=dialog] [role=alert]', { hidden: true });
  const [sharedName, mimeType, userActivated, sharedBytes] = await phone.evaluate(() => window.voucherShared);
  assert.deepEqual([sharedName, mimeType, userActivated], [pdf.fileName, 'application/pdf', true]);
  assert.deepEqual(Buffer.from(sharedBytes), pdfBytes);
  await capture(phone, 'documents-whatsapp-phone');
  await phone.close();
  assert.equal(whatsapp.sends(receipt.receiptNo).length, 0);

  const traderPage = await pageFor(trader);
  const wrongWarehouse = await pageFor(otherTrader);
  await path(wrongWarehouse, location(receipt));
  await wrongWarehouse.waitForFunction(() => {
    const message = document.querySelector('.record-state')?.textContent;
    return ['This receipt is unavailable', 'does not have access to the configured warehouse',
      'Ask your administrator to set the warehouse'].some(label => message?.includes(label));
  }).catch(async cause => { await capture(wrongWarehouse, 'documents-denied'); throw cause; });
  assert.equal(await wrongWarehouse.$('iframe[src^="blob:"]'), null);
  await wrongWarehouse.close();

  await path(traderPage, '/orders/' + order.id + scope);
  await click(traderPage, 'Purchase Order Excel');
  const history = kind => wait(async () => {
    const result = await api('/exports' + scope, { token: trader.accessToken });
    return result.exports.find(item => item.kind === kind && item.status === 'completed');
  }, Boolean, kind + ' export');
  const orderJob = await history('purchase_order');
  assert.deepEqual(orderJob.filters, { orderId: order.id });
  const orderDownload = traderPage.waitForResponse(result => result.url().endsWith('/exports/' + orderJob.id + '/file') && result.ok());
  await click(traderPage, 'Download Excel');
  await orderDownload;
  await click(traderPage, 'Generate PDF');
  await history('purchase_order_pdf');
  await click(traderPage, 'Share on WhatsApp');
  await traderPage.waitForSelector('[role=dialog] a[href^="https://wa.me/"]');
  const supplierChat = new URL(await traderPage.$eval('[role=dialog] a[href^="https://wa.me/"]', link => link.href));
  assert.equal(supplierChat.pathname, '/12025550192');
  assert.ok(supplierChat.searchParams.get('text').includes(order.orderNo));
  assert.ok(!supplierChat.href.includes('/exports/'));
  await capture(traderPage, 'documents-supplier-whatsapp');
  await traderPage.keyboard.press('Escape');

  await path(traderPage, '/reports' + scope + '&kind=goods_received');
  await traderPage.waitForSelector('input[type="date"]');
  assert.equal((await traderPage.$$('input[type="date"]')).length, 2);
  await traderPage.click('[aria-label="Report type"]');
  await click(traderPage, 'Approved Receipt Excel', '[role="option"]');
  await traderPage.waitForFunction(id => [...document.querySelectorAll('option')].some(option => option.value === id), {}, receipt.id);
  await traderPage.select('select:has(option[value="' + receipt.id + '"])', receipt.id);
  await click(traderPage, 'Generate Excel');
  await present(traderPage, 'Export requested.');
  const receiptJob = await history('approved_receipt');
  assert.deepEqual(receiptJob.filters, { receiptId: receipt.id });
  for (const [job, cartons, perCarton] of [[orderJob, 10, 40], [receiptJob, 16, 25]]) {
    const book = new Workbook();
    await book.xlsx.load(await exportFile(job, trader.accessToken));
    const sheet = book.getWorksheet(1);
    assert.deepEqual([sheet.getCell('J10').value, sheet.getCell('K10').value, sheet.getCell('L10').value.result],
      [cartons, perCarton, 400]);
  }
  const action = '#report-actions-' + receiptJob.id;
  await traderPage.waitForSelector(action);
  assert.equal(await traderPage.$eval(action, button => button.closest('tr').cells[0].textContent), 'Approved Receipt Excel');
  await traderPage.focus(action);
  await traderPage.keyboard.press('Enter');
  await click(traderPage, 'View details', '[role="menuitem"]');
  await traderPage.waitForFunction(() => document.querySelector('[role="dialog"] h2')?.textContent === 'Approved Receipt Excel');
  await traderPage.keyboard.press('Escape');
  await traderPage.waitForFunction(selector => document.activeElement === document.querySelector(selector), {}, action);
  await capture(traderPage, 'documents-report-receipt');
  const desktopViewport = traderPage.viewport();
  await traderPage.setViewport({ width: 390, height: 844 });
  await path(traderPage, '/reports' + scope);
  await traderPage.waitForFunction(() => [...document.querySelectorAll('main li strong')].some(node =>
    node.textContent === 'Approved Receipt Excel' && node.getClientRects().length));
  await click(traderPage, 'New export');
  await traderPage.waitForSelector('fieldset', { visible: true });
  await traderPage.setViewport(desktopViewport);
  await path(traderPage, location(receipt));
  await present(traderPage, 'Approved Receipt Excel');
  await present(traderPage, 'Download Excel');

  const deliveryPath = root + '/receipts/' + receipt.id + '/whatsapp';
  const delivery = () => api(deliveryPath, { token: owner.accessToken });
  const state = status => wait(delivery, result => result.status === status, 'WhatsApp ' + status);
  const noAction = async (target, label) => assert.equal(await target.$$eval('button', (buttons, text) =>
    buttons.some(button => button.textContent.trim() === text), label), false);
  const consent = async (index, label, reference) => {
    await click(page, 'Record opt-in or withdrawal');
    await page.waitForSelector('[role="dialog"] input[type="text"], [role="dialog"] input:not([type])');
    const radio = await page.$$('[role="dialog"] input[type="radio"]');
    await radio[index].click();
    await page.type('[role="dialog"] input:not([type])', reference);
    await click(page, 'Save consent', '[role="dialog"] button');
    await page.waitForSelector('[role="dialog"]', { hidden: true });
    await present(page, label);
  };
  await present(page, 'Missing consent');
  await present(page, 'Disabled');
  await noAction(page, 'Retry WhatsApp');
  await consent(0, 'Opted in', 'CASE-95-OPT-IN');
  await noAction(page, 'Retry WhatsApp');

  whatsapp.enable();
  whatsapp.responses.set(receipt.receiptNo, [{ status: 'uncertain' }]);
  await page.reload({ waitUntil: 'domcontentloaded' });
  await click(page, 'Retry WhatsApp');
  await state('queued');
  await whatsapp.sweep();
  await state('uncertain');
  await present(page, 'Delivery uncertain');
  await noAction(page, 'Retry WhatsApp');
  await traderPage.reload({ waitUntil: 'domcontentloaded' });
  await present(traderPage, 'Delivery uncertain');
  await noAction(traderPage, 'Record confirmed nonacceptance');
  await api(deliveryPath + '/recover', { token: trader.accessToken, status: 403,
    json: { action: 'reconcile_not_accepted', evidenceRef: 'CASE-95-PROVIDER' } });

  await click(page, 'Record confirmed nonacceptance');
  await page.waitForSelector('[role="dialog"] input');
  if (!await page.$eval('[role="dialog"] input', input => input === document.activeElement)) await page.keyboard.press('Tab');
  assert.equal(await page.$eval('[role="dialog"] input', input => input === document.activeElement), true);
  await page.keyboard.type('CASE-95-PROVIDER');
  await click(page, 'Record nonacceptance', '[role="dialog"] button');
  await present(page, 'The provider confirmed it did not accept the message.');
  assert.equal(whatsapp.sends(receipt.receiptNo).length, 1);
  await consent(1, 'Withdrawn', 'CASE-95-WITHDRAWAL');
  await noAction(page, 'Retry WhatsApp');
  await consent(0, 'Opted in', 'CASE-95-OPT-IN-AGAIN');
  await click(page, 'Retry WhatsApp');
  await state('queued');
  await whatsapp.sweep();
  const accepted = await state('accepted');
  await present(page, 'Accepted by WhatsApp');
  await present(page, 'Waiting for confirmed delivery.');
  await noAction(page, 'Retry WhatsApp');
  const attempt = accepted.attempts[0];
  await whatsapp.callback({ id: attempt.providerMessageId, biz_opaque_callback_data: attempt.id, status: 'delivered',
    timestamp: String(Math.floor(Date.now() / 1000) + 1) });
  await state('delivered');
  await present(page, 'Delivered');
  assert.equal(whatsapp.sends(receipt.receiptNo).length, 2);
  assert.deepEqual(whatsapp.files.get(pdf.fileName), pdfBytes);
  assert.deepEqual(await whatsapp.counts(receipt.id), { intents: 1, approvals: 1, posts: 1 });
  whatsapp.enable(false);

  const many = await approve('STEP95-MULTIPAGE', 28, 1, 40, { shippingMark: 'STEP95-UNPRICED' });
  const manyPdf = await voucher(many.receipt, 'completed');
  await path(traderPage, location(many.receipt));
  await openPdf(traderPage, manyPdf);

  for (const [language, direction, heading, preview] of [
    ['en', 'ltr', 'Approved receipt documents', 'Preview PDF'],
    ['ar', 'rtl', 'مستندات الاستلام المعتمد', 'معاينة PDF'],
    ['zh-Hans', 'ltr', '已批准收货单文档', '预览 PDF'],
  ]) {
    const narrow = await pageFor(owner, language, true);
    await narrow.setViewport({ width: 320, height: 800 });
    await path(narrow, location(many.receipt));
    await present(narrow, heading);
    assert.deepEqual(await narrow.evaluate(() => [document.documentElement.dir,
      document.documentElement.scrollWidth <= innerWidth]), [direction, true]);
    await narrow.waitForFunction(label => [...document.querySelectorAll('main button')].some(button => button.textContent.trim() === label),
      {}, preview);
    await capture(narrow, 'documents-' + language);
    for (const index of [1, 2, 3, 4, 5]) {
      const tab = 'main [role="tab"]:nth-child(' + index + ')';
      await narrow.click(tab);
      await narrow.waitForSelector(tab + '[aria-selected="true"]');
      assert.deepEqual(await narrow.evaluate(() => {
        const panel = document.querySelector('main [role="tabpanel"]');
        return [document.documentElement.dir, document.documentElement.scrollWidth <= innerWidth, panel.scrollWidth <= panel.clientWidth];
      }), [direction, true, true]);
    }
    await narrow.close();
  }
  console.log('PASS document browser: one-click manual WhatsApp download and chat, native PDF share and cancellation, ordered and actual workbooks, private priced and multipage unpriced PDF preview/download, same voucher job retry, consent and disabled sending, owner uncertainty recovery, exact simulated PDF, keyboard focus, and English/Arabic/Chinese narrow layouts.');
}

module.exports = { checkReceiptDocumentsBrowser };
