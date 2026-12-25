const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { readFile, writeFile } = require('node:fs/promises');
const { join } = require('node:path');
const { approvalDetails } = require('../../server/test/receipt-approval-fixture.cjs');

const route = ({ warehouseId, receipt }) => '/review-queue/' + receipt.reviewId + '?warehouseId=' + warehouseId;
const browserDialog = '[role="dialog"]';
const noteField = browserDialog + ' textarea';

async function checkReviewCorrectionBrowser(api, fixture, accounts, browser, pool) {
  const { warehouse, unassigned: second, supplier: supplierId, customer: customerId, product, password } = fixture;
  const { owner, trader, worker, otherTrader } = accounts;
  const { pageFor, path, present, click, capture, requests, disableReview } = browser;
  let stage = 'seed';
  const page = await pageFor(trader);
  try {
    async function receive(warehouseId, brand, packLines, dimensions = {}) {
      const order = await api('/orders', { token: owner.accessToken, status: 201, json: {
        warehouseId, supplierId, customerId, lines: [{ productId: product, brand, cartons: 10, qtyPerCarton: 40, ...dimensions }],
      } });
      await api('/orders/' + order.id + '/confirm', { token: owner.accessToken, method: 'POST' });
      const receipt = await api('/receipts/confirm', { token: worker.accessToken, json: {
        warehouseId, orderId: order.id, clientOperationId: randomUUID(),
        lines: packLines.map(line => ({ orderLineId: order.lines[0].id, ...line })),
      } });
      return { warehouseId, receipt, order, apiPath: '/warehouses/' + warehouseId + '/receipt-reviews/' + receipt.reviewId };
    }
    const command = (posting, action, token, expectedRevision, fields = {}, status = 200) => api(posting.apiPath + '/' + action, {
      token, status, json: { expectedRevision, clientOperationId: randomUUID(), ...fields },
    });
    const check = (posting, account = trader) => api(posting.apiPath, { token: account.accessToken });
    const brand = 'OFFICE-CORRECTION-400';
    const held = await receive(warehouse, brand, [{
      cartons: 16, unitsPerCarton: 25, totalUnits: 400, lengthCm: 40, widthCm: 50, heightCm: 30,
      modelNo: 'OBSERVED-25', condition: 'damaged', observation: 'Two cartons need inspection.', weightKg: 35,
    }], { lengthCm: 50, widthCm: 40, heightCm: 30 });
    const initial = await check(held);
    const packing = initial.issues.find(issue => issue.kind === 'packing');
    assert.ok(initial.issues.some(issue => issue.kind === 'extra'));
    assert.ok(!initial.issues.some(issue => issue.kind === 'units'));
    assert.equal(initial.viewedAt, null);
    assert.equal(packing.viewedAt, null);
    await command(held, 'reassign', owner.accessToken, initial.revision, { assigneeId: trader.user.id });

    stage = 'comparison and separate view acknowledgments';
    await path(page, '/receipts/' + held.receipt.id);
    await present(page, held.receipt.receiptNo, 'h1');
    assert.equal(new URL(page.url()).pathname, '/review-queue/' + held.receipt.reviewId);
    await present(page, 'Original submission', 'table');
    const compare = label => page.$$eval('table tbody tr', (rows, name) => {
      const row = rows.find(item => item.cells[0].textContent === name);
      return Array.from(row.cells).slice(1).map(cell => cell.querySelector('bdi').textContent);
    }, label);
    assert.deepEqual(await compare('Cartons'), ['10', '16']);
    assert.deepEqual(await compare('Units per carton'), ['40', '25']);
    assert.deepEqual(await compare('Total pieces'), ['400', '400']);
    assert.deepEqual(await page.$$eval('table tbody td bdi[aria-label]', deltas => deltas.map(delta => delta.textContent)), ['+6', '−15']);
    assert.deepEqual(await compare('Model'), ['ORDERED-40', 'OBSERVED-25']);
    assert.deepEqual(await compare('Length'), ['50 cm', '40 cm']);
    assert.deepEqual(await compare('Weight (kg)'), ['Missing on order', '35 kg']);
    await capture(page, 'receipt-comparison');
    await page.focus('main [role="tab"][aria-selected="true"]');
    await page.keyboard.press('ArrowRight');
    await page.waitForFunction(() => document.activeElement?.getAttribute('aria-selected') === 'true' && document.activeElement.textContent.trim() === 'Issues');
    await present(page, 'Packing discrepancy');
    await present(page, 'Extra cartons');
    const openPacking = async () => {
      const button = await page.waitForFunction(() => Array.from(document.querySelectorAll('main li')).find(
        item => item.querySelector('h3')?.textContent === 'Packing discrepancy')?.querySelector('button'));
      await button.asElement().focus();
      await page.keyboard.press('Enter');
      await present(page, 'Packing discrepancy', 'main h2');
      await page.waitForFunction(() => document.activeElement === document.querySelector('main [role="tabpanel"]'));
    };
    const beforeIssue = await check(held);
    assert.ok(beforeIssue.viewedAt);
    assert.equal(beforeIssue.issues.find(issue => issue.id === packing.id).viewedAt, null);
    await openPacking();
    await present(page, 'Viewed');
    await present(page, '15 fewer per carton');
    assert.deepEqual(await page.$$eval('dl[aria-label="Comparison"] dd', values => values.map(value => value.textContent)), ['40', '25']);
    const afterIssue = await check(held);
    assert.ok(afterIssue.issues.find(issue => issue.id === packing.id).viewedAt);
    assert.equal(afterIssue.history.filter(entry => entry.action === 'viewed' && entry.actorId === trader.user.id).length, 2);

    stage = 'return with evidence request and identical retry after lost response';
    await click(page, 'Return for correction');
    await page.waitForSelector(noteField);
    await page.type(noteField, 'Please weigh the cartons again and attach the invoice.');
    await click(page, 'Supplier invoice', browserDialog + ' label');
    await capture(page, 'return-issue');
    requests.dropNext = held.apiPath + '/return';
    await click(page, 'Return for correction', browserDialog + ' button');
    await present(page, 'The request could not be confirmed.', browserDialog);
    await click(page, 'Return for correction', browserDialog + ' button');
    await page.waitForSelector(browserDialog, { hidden: true });
    await present(page, 'Waiting for the original worker to reply.');
    await present(page, 'Awaiting upload');
    const returns = requests.commands.filter(row => row.path === held.apiPath + '/return');
    assert.equal(returns.length, 2);
    assert.deepEqual(returns[0].body, returns[1].body);
    const returned = await check(held);
    assert.equal(returned.history.filter(entry => entry.action === 'returned').length, 1);

    stage = 'original worker reply, saved draft and stale revision reload';
    const reply = { issueId: packing.id, lines: [{ receiptLineId: held.receipt.lines[0].id, weightKg: 32 }],
      note: 'Reweighed at 32 kilograms. Confirmed 25 pieces in each carton.' };
    const otherWorker = await api('/auth/login', { status: 201, json: { phone: '0005', password } });
    await command(held, 'reply', otherWorker.accessToken, returned.revision, reply, 404);
    await command(held, 'reply', worker.accessToken, returned.revision, reply);
    await path(page, route(held) + '&issue=' + packing.id);
    await present(page, reply.note);
    await click(page, 'Resolve issue');
    await page.waitForSelector(noteField);
    const draft = 'Accepted recount and verified packing.';
    await page.type(noteField, draft);
    const replied = await check(held);
    assert.equal(replied.history.find(entry => entry.action === 'replied').actorName, worker.user.name);
    const namedWorkerHistory = (await check(held, worker)).history;
    for (const entry of namedWorkerHistory) {
      assert.equal(entry.actorName, entry.actorId === worker.user.id ? null
        : entry.actorId === owner.user.id ? owner.user.name : trader.user.name);
    }
    const namedReturn = namedWorkerHistory.find(entry => entry.action === 'returned');
    assert.equal(namedReturn.actorName, trader.user.name);
    await pool.query('UPDATE users SET name = $1 WHERE id = $2', ['  ', trader.user.id]);
    try {
      const legacyHistory = (await check(held, worker)).history;
      assert.deepEqual(legacyHistory.map(({ actorName, ...entry }) => entry),
        namedWorkerHistory.map(({ actorName, ...entry }) => entry));
      assert.ok(legacyHistory.filter(entry => entry.actorId === trader.user.id).every(entry => entry.actorName === null));
    } finally {
      await pool.query('UPDATE users SET name = $1 WHERE id = $2', [trader.user.name, trader.user.id]);
    }
    assert.deepEqual((await check(held, worker)).history, namedWorkerHistory);
    const otherIssue = replied.issues.find(issue => issue.kind === 'extra');
    await command(held, 'resolve', owner.accessToken, replied.revision, { issueId: otherIssue.id, note: 'Confirmed the sixteen cartons.' });
    await click(page, 'Resolve issue', browserDialog + ' button');
    await present(page, 'This review changed while you were writing.', browserDialog);
    assert.equal(await page.$eval(noteField, field => field.value), draft);
    await capture(page, 'stale-review-draft');
    await click(page, 'Reload latest revision');
    await page.waitForFunction(() => !document.querySelector('[role="dialog"] [role="alert"]'));
    assert.equal(await page.$eval(noteField, field => field.value), draft);
    await page.type(noteField, ' Office verified the documents.');
    await click(page, 'Resolve issue', browserDialog + ' button');
    await page.waitForSelector(browserDialog, { hidden: true });
    await present(page, 'Issue resolved');
    assert.deepEqual(await page.$$eval('main [role="tabpanel"] h4', rows => rows.map(row => row.textContent)), [
      'Returned for correction', 'Worker replied', 'Issue resolved',
    ]);
    const resolves = requests.commands.filter(row => row.path === held.apiPath + '/resolve');
    assert.equal(resolves.length, 2);
    assert.notEqual(resolves[0].body.clientOperationId, resolves[1].body.clientOperationId);
    assert.ok(resolves[1].body.expectedRevision > resolves[0].body.expectedRevision);
    await click(page, 'Comparison', 'main nav button');
    await present(page, 'Highlighted cells changed', 'main');
    assert.deepEqual(await compare('Weight (kg)'), ['Missing on order', '35 kg', '32 kg']);
    assert.equal(await page.$eval('td[data-changed="true"] bdi', cell => cell.textContent), '32 kg');
    await click(page, 'History', 'main nav button');
    await present(page, reply.note);
    await present(page, draft);
    const viewRows = () => page.$$eval('main [role="tabpanel"] li h3', rows => rows.filter(row => row.textContent === 'Viewed').length);
    assert.equal(await viewRows(), 0);
    await click(page, 'Include view activity', 'main [role="tabpanel"] label');
    assert.ok(await viewRows() > 0);

    stage = 'private supplier paperwork on receipt and dispatch';
    const image = await readFile(join(__dirname, '../../server/dist/assets/receipt-documents/voucher-logo.png'));
    const files = await Promise.all(['supplier_invoice', 'supplier_receipt'].map(purpose => {
      const form = new FormData();
      form.set('uploadId', randomUUID());
      form.set('entityType', 'receipt');
      form.set('entityId', held.receipt.id);
      form.set('purpose', purpose);
      form.set('file', new Blob([image], { type: 'image/png' }), purpose + '.png');
      return api('/files?warehouseId=' + warehouse, { token: worker.accessToken, status: 201, form });
    }));
    await api('/files/' + files[0].id + '/content', { token: worker.accessToken, status: 403 });
    await api('/files/' + files[0].id + '/content', { token: otherTrader.accessToken, status: 404 });
    await path(page, route(held) + '&issue=' + packing.id);
    await present(page, 'Uploaded');
    assert.equal(await page.$('main [aria-label="Preview supplier_receipt.png"]'), null);
    const issuePreview = 'main [aria-label="Preview supplier_invoice.png"]';
    await page.click(issuePreview);
    await page.waitForSelector(browserDialog + ' img[src^="blob:"]');
    assert.equal(await page.$eval(browserDialog + ' a[download]', link => link.download), 'supplier_invoice.png');
    await page.keyboard.press('Escape');
    await page.waitForSelector(browserDialog, { hidden: true });
    await page.waitForFunction(selector => document.activeElement === document.querySelector(selector), {}, issuePreview);
    await capture(page, 'issue-with-evidence');
    await click(page, 'All issues');
    await present(page, 'Extra cartons');
    assert.equal(new URL(page.url()).searchParams.has('issue'), false);
    const verifyPaperwork = async () => {
      await present(page, 'Supplier receipt');
      await present(page, 'Supplier invoice');
      const preview = await page.waitForFunction(() => Array.from(document.querySelectorAll('main li')).find(
        item => item.querySelector('strong')?.textContent === 'Supplier invoice')?.querySelector('button'));
      await preview.asElement().click();
      await page.waitForFunction(() => {
        const img = document.querySelector('[role="dialog"] img');
        return img?.src.startsWith('blob:') && img.complete && img.naturalWidth > 0;
      });
      const link = await page.$eval(browserDialog + ' a[download]', element => [element.href, element.download]);
      assert.ok(link[0].startsWith('blob:'));
      assert.equal(link[1], 'supplier_invoice.png');
      await page.keyboard.press('Escape');
      await page.waitForSelector(browserDialog, { hidden: true });
    };
    await path(page, route(held) + '&tab=evidence');
    await verifyPaperwork();
    let current = await check(held);
    for (const issue of current.issues.filter(entry => entry.status !== 'resolved')) {
      const result = await command(held, 'resolve', owner.accessToken, current.revision, { issueId: issue.id, note: 'Accepted for synthetic dispatch.' });
      current = { ...current, revision: result.revision };
    }
    await command(held, 'approve', owner.accessToken, current.revision, { approval: approvalDetails() });
    const dispatch = await api('/dispatches', { token: worker.accessToken, status: 201, json: {
      warehouseId: warehouse, customerId, clientOperationId: randomUUID(), lines: [{ supplierId, productId: product, brand, cartons: 16 }],
    } });
    await path(page, '/dispatch/' + dispatch.id);
    await verifyPaperwork();
    await capture(page, 'dispatch-paperwork');

    stage = 'dispatch product thumbnail and preview';
    const packingSection = 'section[aria-labelledby="packing-list"]';
    await page.waitForSelector(packingSection + ' span.product-thumbnail svg');
    const photo = new FormData();
    photo.set('sku', 'PICK-SYNTH-25');
    photo.set('photo', new Blob([image], { type: 'image/png' }), 'dispatch-sample.png');
    const catalogProduct = await api('/products/' + product, { token: trader.accessToken, method: 'PATCH', form: photo });
    assert.match(catalogProduct.photoUrl, /^\/api\/v1\/products\/photos\//);
    await page.reload();
    const photoButton = packingSection + ' [role=region] button.product-thumbnail';
    await page.waitForFunction(selector => {
      const img = document.querySelector(selector + ' img');
      return img?.src.startsWith('blob:') && img.complete && img.naturalWidth > 0;
    }, {}, photoButton);
    await page.click(photoButton);
    await page.waitForSelector('[role="dialog"] img[src^="blob:"]');
    await page.keyboard.press('Escape');
    await page.waitForFunction(selector => document.activeElement === document.querySelector(selector), {}, photoButton);
    await page.emulateMediaType('print');
    assert.equal(await page.$eval(photoButton, button => getComputedStyle(button).display), 'none');
    await page.emulateMediaType(null);
    await capture(page, 'dispatch-product-photo');

    stage = 'warehouse-scoped picking list PDF and lot link';
    const dispatchPath = '/dispatches/' + dispatch.id;
    const scopedDispatch = dispatchPath + '?warehouseId=' + warehouse;
    const pdfPath = dispatchPath + '/picking-list?warehouseId=';
    const detail = await api(scopedDispatch, { token: trader.accessToken });
    assert.equal(detail.dispatcherName, worker.user.name);
    assert.equal(detail.lines[0].product.sku, 'PICK-SYNTH-25');
    assert.deepEqual(detail.lines[0].allocations.map(({ receiptId, cartons, qty }) => ({ receiptId, cartons, qty })),
      [{ receiptId: held.receipt.id, cartons: 16, qty: 400 }]);
    assert.deepEqual(await api(dispatchPath, { token: worker.accessToken }), {
      ...dispatch, lines: dispatch.lines.map(line => ({ ...line,
        product: { ...line.product, photoUrl: catalogProduct.photoUrl } })),
    });
    await api(scopedDispatch, { token: worker.accessToken, status: 403 });
    await api(pdfPath + warehouse, { token: worker.accessToken, status: 403 });
    await api(pdfPath + warehouse, { token: otherTrader.accessToken, status: 403 });
    await api(pdfPath + second, { token: owner.accessToken, status: 404 });
    const pdf = await api(pdfPath + warehouse, { token: trader.accessToken, binary: true, timeout: 15_000 });
    assert.ok(pdf.subarray(0, 5).equals(Buffer.from('%PDF-')));
    if (process.env.OFFICE_BROWSER_ARTIFACTS) {
      await writeFile(join(process.env.OFFICE_BROWSER_ARTIFACTS, 'verified-picking-list.pdf'), pdf);
    }
    await present(page, worker.user.name, 'section[aria-labelledby=dispatch-details]');
    const receiptLink = 'main a[href^="/receipts/' + held.receipt.id + '"]';
    assert.equal(await page.$eval(receiptLink, link => new URL(link.href).searchParams.get('warehouseId')), warehouse);
    await page.evaluate(() => {
      window.pickingFile = new Promise(resolve => {
        const click = HTMLAnchorElement.prototype.click;
        HTMLAnchorElement.prototype.click = function () {
          if (!this.download.startsWith('PICK-')) return click.call(this);
          void fetch(this.href).then(res => res.text()).then(pdf => resolve([this.download, pdf.slice(0, 5)]));
        };
      });
    });
    await click(page, 'Picking list PDF', 'main button');
    assert.deepEqual(await page.evaluate(() => window.pickingFile), [
      dispatch.dispatchNo.replace(/^DSP-/, 'PICK-') + '.pdf', '%PDF-',
    ]);
    await page.click(receiptLink);
    await present(page, held.receipt.receiptNo, 'h1');

    stage = 'dispatch history filters, export and mobile cards';
    await path(page, '/dispatch');
    const action = '#dispatch-actions-' + dispatch.id;
    const detailPath = '/dispatch/' + dispatch.id + '?warehouseId=' + warehouse;
    await page.waitForSelector('tbody ' + action);
    assert.equal(await page.$eval('tbody ' + action, el => el.closest('tr').querySelector('a').getAttribute('href')), detailPath);
    await page.focus(action);
    await page.keyboard.press('Enter');
    await page.waitForSelector('[role="menuitem"][href="' + detailPath + '"]');
    await page.keyboard.press('Escape');
    await page.waitForFunction(selector => document.activeElement === document.querySelector(selector), {}, action);
    await page.type('input[type=search]', 'no-such-dispatch');
    await present(page, 'No matching records.', '.record-state');
    await click(page, 'Clear filters', 'button.clear-filters');
    await page.waitForSelector(action);
    await page.click('[aria-label="Customer"]');
    await click(page, 'Sample customer', '[role=option]');
    assert.equal(await page.$eval('main a[href^="/reports"]', link => new URL(link.href).searchParams.get('customerId')), customerId);
    await page.click('[aria-label="Dispatch date"]');
    await page.waitForSelector('[role="dialog"] input[type="date"]');
    const date = await page.$eval('time[datetime]', time => {
      const local = new Date(time.dateTime);
      return [local.getFullYear(), String(local.getMonth() + 1).padStart(2, '0'), String(local.getDate()).padStart(2, '0')].join('-');
    });
    await page.$$eval('[role="dialog"] input[type="date"]', (inputs, value) => {
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      for (const input of inputs) {
        set.call(input, value);
        input.dispatchEvent(new Event('input', { bubbles: true }));
      }
    }, date);
    await page.keyboard.press('Escape');
    await page.waitForFunction(date => {
      const params = new URL(document.querySelector('main a[href^="/reports"]').href).searchParams;
      return params.get('from') === date && params.get('to') === date;
    }, {}, date);
    await page.waitForSelector('tbody ' + action);
    await capture(page, 'dispatch-history');
    for (const locale of ['en', 'ar', 'zh-Hans']) {
      const narrow = await pageFor(trader, locale, true);
      try {
        await narrow.setViewport({ width: 320, height: 800 });
        await path(narrow, '/dispatch');
        await narrow.waitForSelector('li ' + action);
        assert.equal(await narrow.$('main table'), null);
        assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), locale);
        assert.equal(await narrow.$$eval('li:has(' + action + ') dl dd', cells => cells.length), 3);
        if (locale === 'en') await capture(narrow, 'dispatch-history-mobile');
        await narrow.click(action);
        await narrow.click('[role="menuitem"][href="' + detailPath + '"]');
        await narrow.waitForFunction(url => location.pathname + location.search === url, {}, detailPath);
        await narrow.waitForSelector(packingSection + ' li button.product-thumbnail');
        assert.equal(await narrow.$eval(packingSection + ' table', table => table.checkVisibility()), false);
        assert.ok(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), locale);
      } finally { await narrow.close(); }
    }
    console.log('PASS Dispatch history: customer and date filters, export parameters, keyboard row menu, and mobile cards in EN/AR/ZH.');

    stage = 'dispatch pagination and SKU search beyond the previous 200-record cap';
    await pool.query(`INSERT INTO dispatches (tenant_id, warehouse_id, dispatch_no, customer_id, dispatched_at, dispatched_by)
      SELECT tenant_id, warehouse_id, 'TEST-HISTORY-' || n, customer_id, dispatched_at + n * interval '1 second', dispatched_by
      FROM dispatches CROSS JOIN generate_series(1, 205) AS n WHERE id=$1`, [dispatch.id]);
    const query = '/dispatches?warehouseId=' + warehouse;
    const workerHistory = await api(query, { token: worker.accessToken });
    assert.equal(workerHistory.dispatches.length, 200);
    assert.ok(!workerHistory.dispatches.some(row => row.id === dispatch.id));
    await api(query + '&page=1', { token: worker.accessToken, status: 403 });
    await api(query + '&page=1', { token: otherTrader.accessToken, status: 403 });
    const paged = await api(query + '&page=2', { token: trader.accessToken });
    assert.equal(paged.page, 2);
    assert.equal(paged.hasMore, true);
    assert.equal(paged.dispatches.length, 8);
    await page.reload();
    await click(page, '', 'main button[aria-label="Next page"]');
    await present(page, 'Page 2', 'main nav');
    await page.type('input[type=search]', 'PICK-SYNTH-25');
    await page.waitForSelector('tbody ' + action);
    assert.equal((await page.$$('tbody tr')).length, 1);
    console.log('PASS picking list: 16 cartons and 400 pieces, linked lot, private PDF download and warehouse/role denial, mobile packing cards and search across older history.');

    stage = 'split pack fallback, cross-warehouse denial and localized narrow layouts';
    const split = await receive(second, 'OFFICE-CORRECTION-SPLIT', [{ cartons: 5, unitsPerCarton: 30 }, { cartons: 5 }]);
    await api(split.apiPath, { token: trader.accessToken, status: 403 });
    await path(page, route(split));
    await present(page, 'This receipt is unavailable', '.record-state');
    const ownerPage = await pageFor(owner);
    await path(ownerPage, route(split));
    await present(ownerPage, 'Ningbo Warehouse');
    await present(ownerPage, 'Pack 1');
    await present(ownerPage, 'Pack 2');
    await ownerPage.waitForFunction(() => Array.from(document.querySelectorAll('main [aria-pressed]')).length === 2);
    const inferredPack = await ownerPage.waitForFunction(() => Array.from(document.querySelectorAll('main [aria-pressed]'))
      .find(item => item.textContent.includes('200 (inferred)')));
    await inferredPack.asElement().click();
    await present(ownerPage, 'Packing inferred from the order is unverified.');
    await present(ownerPage, 'Missing on order', 'table');
    await capture(ownerPage, 'split-pack');
    await click(ownerPage, 'View purchase order', 'main a');
    await present(ownerPage, split.order.orderNo, 'h1');
    assert.equal(new URL(ownerPage.url()).searchParams.get('warehouseId'), second);
    await path(page, '/orders/' + split.order.id + '?warehouseId=' + second);
    await present(page, 'This order is unavailable', '.record-state');
    for (const [language, text, direction, issueActivity] of [
      ['en', 'Original submission', 'ltr', 'Issue activity'],
      ['ar', 'إرسال العامل الأصلي', 'rtl', 'سجل الملاحظة'], ['zh-Hans', '原始提交', 'ltr', '问题处理记录'],
    ]) {
      const localized = await pageFor(owner, language, true);
      await path(localized, route(split));
      await present(localized, text, 'table');
      assert.deepEqual(await localized.evaluate(() => {
        const region = document.querySelector('main [role="region"]');
        return [document.documentElement.dir, document.documentElement.scrollWidth <= window.innerWidth, region.scrollWidth <= region.clientWidth];
      }), [direction, true, true]);
      await capture(localized, 'review-' + language);
      await localized.setViewport({ width: 320, height: 800 });
      await path(localized, route(held) + '&issue=' + packing.id);
      await present(localized, issueActivity, 'main [role="tabpanel"]');
      assert.deepEqual(await localized.evaluate(() => {
        const panel = document.querySelector('main [role="tabpanel"]');
        return [document.documentElement.dir, document.documentElement.scrollWidth <= innerWidth, panel.scrollWidth <= panel.clientWidth];
      }), [direction, true, true]);
      await capture(localized, 'issue-' + language);
    }
    stage = 'legacy receipt keeps its finding action';
    await disableReview(warehouse);
    const legacy = await receive(warehouse, 'OFFICE-CORRECTION-LEGACY', [{ cartons: 8 }]);
    const legacyDetail = await api('/receipts/' + legacy.receipt.id, { token: trader.accessToken });
    assert.equal(legacyDetail.reviewId, undefined);
    assert.equal(legacyDetail.findings.length, 1);
    const legacyFinding = legacyDetail.findings[0];
    const findingsPath = '/receiving?tab=findings';
    await path(page, findingsPath);
    const actionSelector = '#finding-actions-' + legacyFinding.id;
    await page.waitForSelector(actionSelector);
    await page.focus(actionSelector);
    await page.keyboard.press('Enter');
    await click(page, 'Review finding', '[role=menuitem]');
    await present(page, legacy.receipt.receiptNo, '[role=dialog]');
    await page.keyboard.press('Escape');
    await page.waitForFunction(selector => document.activeElement === document.querySelector(selector), {}, actionSelector);
    const phone = await pageFor(trader, 'en', true);
    try {
      await path(phone, findingsPath);
      await phone.waitForSelector('li ' + actionSelector);
      assert.equal(await phone.$('main table'), null);
      assert.ok(await phone.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
    } finally {
      await phone.close();
    }
    await path(page, '/receipts/' + legacy.receipt.id);
    await present(page, legacy.receipt.receiptNo, 'h1');
    assert.equal(new URL(page.url()).pathname, '/receipts/' + legacy.receipt.id);
    await click(page, 'Review', 'main button');
    await page.waitForSelector(noteField);
    await page.type(noteField, 'Reviewed the legacy shortage.');
    await click(page, 'Resolve finding', browserDialog + ' button');
    await page.waitForSelector(browserDialog, { hidden: true });
    const resolvedLegacy = await api('/receipts/' + legacy.receipt.id, { token: trader.accessToken });
    assert.equal(resolvedLegacy.findings.find(item => item.id === legacyFinding.id).status, 'resolved');
    console.log('PASS review-correction browser: equal pieces with packing and carton differences, revision history, views, return and reply, exact replay, stale draft recovery, private receipt and dispatch paperwork, legacy findings, split packing, warehouse scope, keyboard, narrow Arabic RTL and Simplified Chinese.');
  } catch (error) {
    if (process.env.OFFICE_BROWSER_ARTIFACTS) await capture(page, 'correction-failure');
    throw new Error(stage + ': ' + error.message, { cause: error });
  }
}

module.exports = { checkReviewCorrectionBrowser };
