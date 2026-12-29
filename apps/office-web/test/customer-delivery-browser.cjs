const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkCustomerDeliveryBrowser(api, fixture, accounts, browser, hooks, documents) {
  const { warehouse, unassigned, customer, product } = fixture;
  const { owner, worker, trader } = accounts;
  const { page, pageFor, path, present, click, capture, requests } = browser;
  const token = owner.accessToken;
  const workerToken = worker.accessToken;
  const firstLineId = randomUUID();
  const receiptLineId = randomUUID();
  const receipt = await api('/receipts/confirm', { token: workerToken, json: {
    source: 'customer_delivery', clientOperationId: randomUUID(), warehouseId: warehouse,
    receivedAt: new Date().toISOString(), proposedCustomerName: 'Pilot Export Customer', shippingMark: 'PILOT-22',
    lines: [
      { receiptLineId: firstLineId, description: 'Pilot appliances', cartons: 20, cbmBasis: 'row_total', cbmValue: 3.32 },
      { receiptLineId, description: 'Pilot spare parts', cartons: 2, cbmBasis: 'per_carton', cbmValue: 0.402 },
    ],
  } });
  const reviewApi = '/warehouses/' + warehouse + '/receipt-reviews/' + receipt.reviewId;
  const query = '?warehouseId=' + warehouse;
  const reviewUrl = '/review-queue/' + receipt.reviewId + query;
  const review = () => api(reviewApi, { token });
  const approval = () => api(reviewApi + '/approval', { token });
  const directStock = async () => {
    const result = await api('/receipts/' + receipt.id, { token });
    return result.stockMovements.reduce((total, movement) => total + movement.cartons, 0);
  };
  const pick = async (active, label, value) => {
    const handle = await active.waitForFunction((text, selected) => {
      const control = [...document.querySelectorAll('label')].find(item => item.textContent.trim() === text)?.control;
      return control instanceof HTMLSelectElement && !control.disabled &&
        [...control.options].some(option => option.value === selected) ? control : false;
    }, {}, label, value);
    await handle.asElement().select(value);
  };
  const fill = async (active, label, value) => {
    const handle = await active.waitForFunction(text =>
      [...document.querySelectorAll('label')].find(item => item.textContent.trim() === text)?.control,
    {}, label);
    await handle.asElement().type(value);
  };

  assert.equal(receipt.orderId, null);
  assert.equal(await directStock(), 0);
  const orderFetches = [];
  page.on('request', request => {
    if (/\/api\/v1\/orders\/[^/]+$/.test(new URL(request.url()).pathname)) orderFetches.push(request.url());
  });
  await path(page, '/review-queue');
  await present(page, receipt.receiptNo, 'main tbody');
  await present(page, 'Customer delivery', 'main tbody');
  const receiptLink = 'main tbody a[href="' + reviewUrl + '"]';
  await page.waitForSelector(receiptLink, { visible: true });
  assert.deepEqual(await page.$$eval(receiptLink, links => links.map(link => link.textContent.trim())), [receipt.receiptNo]);
  await page.click(receiptLink);
  await present(page, 'Pilot appliances');
  assert.equal(await page.$('main a[href^="/orders/"]'), null);
  assert.deepEqual(orderFetches, []);
  await present(page, '3.320 m³');
  await present(page, '0.804 m³');
  await present(page, 'Carrier-declared cartons');
  assert.deepEqual(await page.$$eval('[role=tab]', tabs => tabs.map(tab => tab.textContent.trim())),
    ['Comparison', 'Issues', 'Evidence', 'Approval', 'History']);
  await page.focus('[role=tab][aria-selected=true]');
  await page.keyboard.press('End');
  await page.waitForFunction(() => document.querySelector('[role=tab][aria-selected=true]')?.textContent.trim() === 'History');
  await page.keyboard.press('Home');
  await page.waitForFunction(() => document.querySelector('[role=tab][aria-selected=true]')?.textContent.trim() === 'Comparison');
  const submission = await page.waitForSelector('[aria-label="Goods and stock products"] details summary');
  assert.equal(await submission.evaluate(node => node.parentElement.open), false);
  await capture(page, 'direct-review-desktop', true);
  await submission.click();
  await present(page, 'Original submission', 'main details table');
  await submission.click();

  for (const [language, customerLabel, productLabel] of [
    ['en', 'Confirm stock customer', 'Resolve product identity'],
    ['ar', 'تأكيد عميل المخزون', 'تحديد هوية المنتج'],
    ['zh-Hans', '确认库存客户', '识别产品'],
  ]) {
    const narrow = await pageFor(owner, language, true);
    await path(narrow, reviewUrl);
    await present(narrow, 'Pilot spare parts');
    assert.equal(await narrow.evaluate(() => document.documentElement.dir), language === 'ar' ? 'rtl' : 'ltr');
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
    await capture(narrow, 'direct-review-narrow-' + language, true);
    for (const [dialog, label] of [['customer', customerLabel], ['product', productLabel]]) {
      await click(narrow, label, 'main button');
      await narrow.waitForSelector('[role=dialog]', { visible: true });
      assert.ok(await narrow.$eval('[role=dialog]', node => {
        const bounds = node.getBoundingClientRect();
        return bounds.left >= 0 && bounds.right <= innerWidth && node.scrollWidth <= node.clientWidth;
      }));
      await capture(narrow, 'direct-' + dialog + '-narrow-' + language);
      await narrow.keyboard.press('Escape');
      await narrow.waitForSelector('[role=dialog]', { hidden: true });
      await narrow.waitForFunction(text => document.activeElement?.textContent.trim() === text, {}, label);
    }
    await narrow.close();
  }

  await click(page, 'Confirm stock customer');
  await present(page, 'Pilot Export Customer', '[role=dialog]');
  await present(page, 'PILOT-22', '[role=dialog]');
  assert.equal(await page.$eval('[role=dialog] button[type=submit]', button => button.disabled), true);
  await capture(page, 'direct-confirm-customer');
  await pick(page, 'Customer', customer);
  await click(page, 'Confirm stock customer', '[role=dialog] button');
  await page.waitForFunction(() => !document.querySelector('[role=dialog]'));
  assert.equal((await review()).confirmedCustomerId, customer);

  const openMapping = async name => {
    const handle = await page.waitForFunction(value =>
      [...document.querySelectorAll('main section button')].find(button =>
        button.textContent.trim() === 'Resolve product identity' && button.parentElement.parentElement.textContent.includes(value)),
    {}, name);
    await handle.asElement().click();
  };
  const map = async name => {
    await openMapping(name);
    await present(page, name, '[role=dialog]');
    if (name === 'Pilot appliances') {
      await click(page, 'Create verified catalog product', '[role=dialog] fieldset label');
      await page.waitForSelector('[role=dialog] input[value="Pilot appliances"]');
      await click(page, 'Match existing catalog product', '[role=dialog] fieldset label');
      await capture(page, 'direct-resolve-product');
    }
    await pick(page, 'Product', product);
    await fill(page, 'Resolution note', 'Checked catalog match');
    await click(page, 'Save product resolution', '[role=dialog] button');
    await page.waitForFunction(() => !document.querySelector('[role=dialog]'));
    const latest = await review();
    await page.waitForFunction(revision => [...document.querySelectorAll('main aside span')]
      .some(node => node.textContent.trim() === 'Revision ' + revision), {}, latest.revision);
  };

  await map('Pilot appliances');
  const target = await page.waitForFunction(() => [...document.querySelectorAll('main button')]
    .find(button => button.textContent.includes('Return') &&
      button.parentElement.parentElement.textContent.includes('Pilot spare parts')));
  await target.asElement().click();
  await fill(page, 'Question for the worker', 'Please confirm the second row.');
  await click(page, 'Product photo', '[role=dialog] fieldset label');
  await click(page, 'Return for correction', '[role=dialog] button');
  await page.waitForFunction(() => !document.querySelector('[role=dialog]'));
  const returned = await review();
  const issue = returned.issues.find(item => item.receiptLineId === receiptLineId);
  assert.ok(issue);
  await api(reviewApi + '/reply', { token: workerToken, json: {
    issueId: issue.id, clientOperationId: randomUUID(), expectedRevision: returned.revision,
    note: 'Second row confirmed', lines: [{ receiptLineId, cartons: 2 }],
  } });
  await path(page, reviewUrl + '&issue=' + issue.id);
  await present(page, 'Second row confirmed');
  assert.deepEqual(issue.requiredEvidence, ['piece_photo']);
  const photo = async (target, purpose = 'piece_photo', entityType = 'receipt_line') => {
    const form = new FormData();
    const bytes = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=', 'base64');
    for (const [key, value] of Object.entries({
      uploadId: randomUUID(), purpose, entityType, entityId: target,
    })) form.set(key, value);
    form.set('file', new Blob([bytes], { type: 'image/png' }), 'pilot.png');
    return api('/files' + query, { form, token: workerToken, status: 201 });
  };
  await photo(firstLineId);
  const replied = await review();
  await api(reviewApi + '/resolve', { token, json: {
    expectedRevision: replied.revision, clientOperationId: randomUUID(), issueId: issue.id, note: 'Count verified',
  } });
  await photo(firstLineId, 'receipt_photo');
  await photo(firstLineId, 'carton_label');
  await photo(firstLineId, 'damage_photo');
  await photo(receipt.id, 'receipt_photo', 'receipt');
  await photo(receipt.id, 'customer_mark', 'receipt');

  await path(page, reviewUrl + '&tab=issues');
  await present(page, 'Row 2 · Pilot spare parts', 'main [role=tabpanel] li');
  assert.equal(await page.$eval('main [role=tabpanel] h2', heading => heading.textContent), 'Issues');
  await capture(page, 'direct-issues-desktop', true);

  await path(page, reviewUrl);
  const openRowEvidence = async name => {
    const target = await page.waitForFunction(value => [...document.querySelectorAll('main button')]
      .find(button => button.textContent.trim() === 'View row evidence' && button.parentElement.parentElement.textContent.includes(value)),
    {}, name);
    await target.asElement().click();
    await present(page, name, 'main [role=tabpanel]');
  };
  await openRowEvidence('Pilot spare parts');
  await present(page, 'Files: 0', 'main [role=tabpanel]');
  await click(page, 'Show all evidence');
  await present(page, 'Files: 6', 'main [role=tabpanel]');
  for (const [kind, scope] of [
    ['Receipt overview photo', 'Whole delivery'],
    ['Customer mark', 'Whole delivery'],
    ['Item photo', 'Row 1 · Pilot appliances'],
    ['Piece photo', 'Row 1 · Pilot appliances'],
    ['Carton label', 'Row 1 · Pilot appliances'],
    ['Damage photo', 'Row 1 · Pilot appliances'],
  ]) {
    await page.waitForSelector('main button[aria-label="View photo ' + kind + ' · ' + scope + '"] img');
  }
  const captionTops = await page.$$eval('main button[aria-label^="View photo "] > span',
    captions => captions.map(caption => caption.getBoundingClientRect().top));
  assert.equal(captionTops.length, 6);
  assert.ok(Math.max(...captionTops) - Math.min(...captionTops) <= 1);
  await capture(page, 'direct-evidence-desktop', true);
  await page.click('main button[aria-label="View photo Item photo · Row 1 · Pilot appliances"]');
  await present(page, 'Item photo · Row 1 · Pilot appliances', '[role=dialog] h2');
  const download = await page.waitForSelector('[role=dialog] a[download="pilot.png"]');
  await download.dispose();
  await page.keyboard.press('Escape');
  await page.waitForSelector('[role=dialog]', { hidden: true });

  for (const language of ['en', 'ar', 'zh-Hans']) {
    const narrow = await pageFor(owner, language, true);
    await path(narrow, reviewUrl + '&tab=evidence');
    await narrow.waitForFunction(() => document.querySelectorAll('main [role=tabpanel] button img').length === 6);
    assert.equal(await narrow.evaluate(() => document.documentElement.dir), language === 'ar' ? 'rtl' : 'ltr');
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    await capture(narrow, 'direct-evidence-narrow-' + language, true);
    await narrow.close();
  }
  await click(page, 'Comparison', '[role=tab]');
  await openRowEvidence('Pilot appliances');
  await present(page, 'Files: 4', 'main [role=tabpanel]');
  await click(page, 'Comparison', '[role=tab]');
  await map('Pilot spare parts');

  const traderPage = await pageFor(trader);
  await path(traderPage, reviewUrl + '&tab=approval');
  await traderPage.waitForSelector('main', { visible: true });
  assert.equal(await traderPage.$('main button[type=submit]'), null);
  await path(traderPage, '/receipts/' + receipt.id + '?warehouseId=' + unassigned);
  await present(traderPage, 'This receipt is unavailable');

  await path(page, '/receipts/' + receipt.id + query);
  await present(page, 'Pilot spare parts');
  await click(page, 'Approval', '[role=tab]');
  await present(page, 'Missing');
  assert.equal(await page.$eval('main button[type=submit]', button => button.disabled), true);
  await photo(receiptLineId);
  await path(page, reviewUrl + '&tab=approval');
  await fill(page, 'Pilot spare parts', 'Handle upright');
  if (documents) {
    await fill(page, 'Customer email', 'reviewed@example.test');
    await fill(page, 'WhatsApp number (E.164)', '+12025550143');
  }
  await click(page, 'Unpriced', 'fieldset label');
  requests.before = { path: reviewApi + '/approve', run: async () => {
    const current = await review();
    await api(reviewApi + '/confirm-customer', { token, json: {
      clientOperationId: randomUUID(), expectedRevision: current.revision, customerId: customer,
    } });
  } };
  await click(page, 'Approve and release');
  await click(page, 'Reload latest revision');
  await page.waitForFunction(() => [...document.querySelectorAll('main button[type=submit]')].some(button => !button.disabled));
  assert.equal(await page.$eval('main textarea[maxlength="2000"]:last-of-type', node => node.value) === 'Handle upright' ||
    await page.$$eval('main textarea', nodes => nodes.some(node => node.value === 'Handle upright')), true);
  requests.dropNext = reviewApi + '/approve';
  await click(page, 'Approve and release');
  await click(page, 'Retry same approval');
  await present(page, '22 cartons', 'main [role=tabpanel] [role=status]');
  const approvals = requests.commands.filter(command => command.path === reviewApi + '/approve');
  assert.equal(approvals.length, 3);
  assert.deepEqual(approvals.at(-1).body, approvals.at(-2).body);
  assert.equal(await directStock(), 22);
  assert.equal(await hooks.documents.jobCount(receipt.id, 'receipt_voucher'), 1);
  const approved = await approval();
  assert.equal(approved.totals.cbm, '4.124000');
  assert.equal(approved.pricing.ratePerCbm, null);
  assert.ok(approved.lines.some(line => line.customerNote === 'Handle upright'));
  assert.deepEqual(orderFetches, []);
  await capture(page, 'direct-approval-desktop');
  const warehouseQueue = '/warehouses/' + warehouse + '/receipt-reviews';
  const dashboardQueue = '/receipt-reviews/dashboard?warehouseId=' + warehouse + '&status=approved';
  for (const [url, accountToken, separator] of [[warehouseQueue, trader.accessToken, '?'], [dashboardQueue, token, '&']]) {
    const direct = await api(url + separator + 'source=customer_delivery', { token: accountToken });
    assert.ok(direct.reviews.some(row => row.id === receipt.reviewId && row.status === 'approved'));
    assert.ok(direct.reviews.every(row => row.source === 'customer_delivery'));
    const purchase = await api(url + separator + 'source=purchase_order', { token: accountToken });
    assert.ok(purchase.reviews.every(row => row.source !== 'customer_delivery' && row.orderId));
    await api(url + separator + 'source=invalid', { token: accountToken, status: 400 });
  }
  for (const active of [page, traderPage]) {
    await path(active, '/review-queue');
    await active.waitForSelector('main [aria-label="Delivery type"]', { visible: true });
    await active.click('main [aria-label="Delivery type"]');
    await click(active, 'Customer deliveries', '[role=option]');
    await active.click('main [aria-label="Status"]');
    await click(active, 'Approved', '[role=option]');
    await present(active, receipt.receiptNo, 'main tbody');
    assert.equal(await active.$$eval('main tbody tr', rows => rows.length), 1);
    await capture(active, active === page ? 'approved-customer-filter-owner' : 'approved-customer-filter-trader');
    await active.click('main [aria-label="Delivery type"]');
    await click(active, 'Purchase order receipts', '[role=option]');
    await active.waitForFunction(no => !document.querySelector('main tbody')?.textContent.includes(no), {}, receipt.receiptNo);
  }
  await path(page, reviewUrl + '&tab=approval');
  for (const language of ['en', 'ar', 'zh-Hans']) {
    const narrow = await pageFor(owner, language, true);
    await path(narrow, reviewUrl + '&tab=approval');
    await present(narrow, receipt.receiptNo, 'main h1');
    await narrow.waitForSelector('main [role=status]', { visible: true });
    assert.equal(await narrow.evaluate(() => document.documentElement.dir), language === 'ar' ? 'rtl' : 'ltr');
    assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth));
    await capture(narrow, 'direct-approval-narrow-' + language);
    await narrow.close();
  }
  if (documents) {
    await require('./direct-document-browser.cjs').checkDirectDocuments(api, fixture, browser, token, workerToken, receipt, documents.mail, documents.Workbook);
  }
  console.log('PASS direct delivery browser review, targeted worker reply, customer and product mapping, and 22-carton release');
}

module.exports = { checkCustomerDeliveryBrowser };
