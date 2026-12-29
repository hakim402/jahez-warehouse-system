const assert = require('node:assert/strict');
const { createRequire } = require('node:module');
const { randomUUID } = require('node:crypto');
const { writeFile } = require('node:fs/promises');
const { resolve } = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');

async function checkDirectDocuments(api, fixture, browser, token, workerToken, receipt, mail, Workbook) {
  const { page, click, present, capture } = browser;
  const query = '?warehouseId=' + fixture.warehouse;
  const base = '/warehouses/' + fixture.warehouse + '/receipts/' + receipt.id;
  const read = path => api(path, { token });
  const voucher = () => read('/exports/receipt-voucher/' + receipt.id + query);
  await page.evaluate(() => {
    window.pilotDownloads = [];
    const click = HTMLAnchorElement.prototype.click;
    HTMLAnchorElement.prototype.click = function () {
      if (!this.download || !this.href.startsWith('blob:')) return click.apply(this, arguments);
      const name = this.download;
      void fetch(this.href).then(response => response.blob()).then(async blob => {
        window.pilotDownloads.push({ name, bytes: [...new Uint8Array(await blob.arrayBuffer())] });
      });
    };
    document.addEventListener('click', event => {
      const link = event.target.closest('a');
      if (link?.href.startsWith('https://wa.me/')) {
        event.preventDefault();
        window.pilotChat = link.href;
      }
    }, { capture: true });
  });

  mail.enable();
  assert.equal((await read(base + '/email')).status, 'not_requested');
  assert.equal((await read(base + '/whatsapp/manual')).status, 'not_confirmed');
  await click(page, 'Preview PDF');
  await page.waitForSelector('iframe[src^="blob:"]', { visible: true });
  await capture(page, 'direct-voucher-preview');
  await page.keyboard.press('Escape');
  await click(page, 'Download PDF', 'main button');
  await click(page, 'Generate Excel');
  await click(page, 'Download Excel');
  await click(page, 'Generate Customer Delivery Excel');
  await click(page, 'Download Customer Delivery Excel');
  await page.waitForFunction(() => window.pilotDownloads.length >= 3);
  await capture(page, 'customer-delivery-workbook-desktop');
  const downloads = await page.evaluate(() => window.pilotDownloads);
  const pdf = Buffer.from(downloads.find(file => file.name.endsWith('.pdf')).bytes);
  const job = await voucher();
  const serverRequire = createRequire(resolve(__dirname, '../../server/package.json'));
  const { getDocument } = await import(serverRequire.resolve('pdfjs-dist/legacy/build/pdf.mjs'));
  const rendered = getDocument({ data: Uint8Array.from(pdf), useSystemFonts: false, verbosity: 0 });
  try {
    const doc = await rendered.promise;
    const renderedPage = await doc.getPage(1);
    const text = (await renderedPage.getTextContent()).items.map(item => item.str).join(' ');
    for (const value of ['Pilot spare parts', 'Handle upright', '4.124000', 'CBM Cost', 'Total Cost']) {
      assert.ok(text.includes(value), value);
    }
    assert.ok(!text.includes('USD') && !text.includes('Please confirm the second row'));
  } finally { await rendered.destroy(); }
  assert.deepEqual(pdf, await api('/exports/' + job.id + '/file', { token, binary: true }));
  const book = new Workbook();
  await book.xlsx.load(Buffer.from(downloads.find(file => file.name.startsWith('approved-receipt-')).bytes));
  const sheet = book.getWorksheet(1);
  assert.deepEqual(['G10','J10','G11','J11'].map(cell => sheet.getCell(cell).value), ['Pilot appliances',20,'Pilot spare parts',2]);
  assert.equal(sheet.getCell('P14').value.result, 4.124);

  const customerBook = new Workbook();
  const workbookBytes = Buffer.from(downloads.find(file => file.name.startsWith('customer-delivery-')).bytes);
  await customerBook.xlsx.load(workbookBytes);
  const deliverySheet = customerBook.getWorksheet('Customer Delivery');
  assert.equal(deliverySheet.getCell('D6').value.result, 22);
  assert.equal(deliverySheet.getCell('J6').value.result, 4.124);
  assert.equal(deliverySheet.getCell('G11').text, 'Pilot spare parts\nHandle upright');
  assert.equal(deliverySheet.getCell('N11').value, null);
  assert.equal(deliverySheet.getImages().length, 2);
  if (process.env.OFFICE_BROWSER_ARTIFACTS) {
    await writeFile(resolve(process.env.OFFICE_BROWSER_ARTIFACTS, 'verified-customer-delivery.xlsx'), workbookBytes);
  }
  const viewport = page.viewport();
  await page.setViewport({ ...viewport, width: 390 });
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true);
  await page.$eval('[data-kind="customer_delivery_excel"]', icon => icon.scrollIntoView({ block: 'center' }));
  await capture(page, 'customer-delivery-workbook-narrow');
  await page.setViewport(viewport);

  await click(page, 'Email voucher');
  assert.equal(await page.$eval('[role=dialog] input[type=email]', input => input.readOnly && input.value), 'reviewed@example.test');
  mail.rejectNext();
  await click(page, 'Send email', '[role=dialog] button');
  const emailPath = base + '/email';
  for (let i = 0; i < 30 && (await read(emailPath)).status !== 'failed'; i++) {
    await mail.sweep();
    await delay(200);
  }
  assert.equal((await read(emailPath)).status, 'failed');
  await page.waitForFunction(() => !document.querySelector('[role=dialog]'));
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await click(page, 'Review receipt email');
  await click(page, 'Queue email', '[role=dialog] button');
  const sent = () => mail.sent.filter(message => message.to === 'reviewed@example.test');
  for (let i = 0; i < 30 && sent().length === 0; i++) {
    await mail.sweep();
    await delay(200);
  }
  assert.equal((await read(base + '/email')).status, 'accepted');
  assert.equal(sent().length, 1);
  assert.deepEqual(sent()[0].bytes, pdf);

  await click(page, 'Share on WhatsApp');
  const open = 'Download PDF & Open WhatsApp';
  await click(page, open, '[role=dialog] a');
  assert.match(await page.$eval('[role=dialog] a[href^="https://wa.me/"]', anchor => anchor.href), /^https:\/\/wa\.me\/12025550143\?/);
  assert.equal((await read(base + '/whatsapp/manual')).status, 'not_confirmed');
  await click(page, 'Confirm I sent the PDF', '[role=dialog] button');
  await present(page, 'WhatsApp · Staff confirmed', '[role=dialog]');
  const manual = await read(base + '/whatsapp/manual');
  assert.equal(manual.status, 'staff_confirmed');
  assert.equal(manual.documentJobId, job.id);
  assert.ok(manual.confirmedAt && manual.confirmedBy);
  await page.keyboard.press('Escape');
  await capture(page, 'direct-sharing-confirmed');

  const row = randomUUID();
  const noContacts = await api('/receipts/confirm', { token: workerToken, json: {
    source: 'customer_delivery', clientOperationId: randomUUID(), warehouseId: fixture.warehouse,
    receivedAt: new Date().toISOString(), customerId: fixture.customer,
    lines: [{ receiptLineId: row, description: 'No-contact sample', cartons: 1 }],
  } });
  const noContactsReview = '/warehouses/' + fixture.warehouse + '/receipt-reviews/' + noContacts.reviewId;
  let revision = 1;
  const command = async (action, input) => {
    const updated = await api(noContactsReview + '/' + action, { token, json: {
      ...input, expectedRevision: revision, clientOperationId: randomUUID(),
    } });
    revision = updated.revision;
  };
  await command('confirm-customer', { customerId: fixture.customer });
  await command('identify', { receiptLineId: row, productId: fixture.product, disposition: 'accepted', note: 'Verified' });
  await command('approve', { approval: { customerName: 'No-contact sample', pricing: { decision: 'unpriced' } } });
  await browser.path(page, '/review-queue/' + noContacts.reviewId + query + '&tab=approval');
  await present(page, 'The approved voucher has no recipient email.', 'main');
  await present(page, 'The approved voucher has no WhatsApp number.', 'main');
  assert.equal(await page.$$eval('main button', buttons => buttons.some(button => /Email voucher|Share on WhatsApp/.test(button.textContent))), false);
  console.log('PASS approved direct PDF and workbook, explicit email, and staff-only WhatsApp confirmation');
}

module.exports = { checkDirectDocuments };
