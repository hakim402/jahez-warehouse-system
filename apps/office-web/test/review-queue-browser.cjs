const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { createServer, request: proxyRequest } = require('node:http');
const { readFile } = require('node:fs/promises');
const { createRequire } = require('node:module');
const { resolve, extname, join } = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');
const { approvalDetails } = require('../../server/test/receipt-approval-fixture.cjs');

const fromServer = createRequire(resolve(__dirname, '../../server/package.json'));
const { checkReceiptApprovalBrowser } = require('./receipt-approval-browser.cjs');
const { checkReviewCorrectionBrowser } = require('./review-correction-browser.cjs');
const mimeTypes = {
  '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.woff2': 'font/woff2',
};

async function checkReviewQueueBrowser(api, origin, fixture, pool, browserChecks) {
  const { warehouse, unassigned: second, supplier, customer, password, product } = fixture;
  const login = phone => api('/auth/login', { status: 201, json: { phone, password } });
  const [owner, trader, worker, otherTrader] = await Promise.all(['0001', '0002', '0003', '0006'].map(login));
  const tenant = owner.user.tenantId;
  await pool.query("UPDATE warehouses SET name = CASE WHEN id=$1 THEN 'Yiwu Warehouse' ELSE 'Ningbo Warehouse' END, receipt_review_enabled=true WHERE id IN ($1,$2)", [warehouse, second]);
  await pool.query('INSERT INTO memberships (tenant_id,user_id,warehouse_id) VALUES ($1,$2,$4),($1,$3,$4)',
    [tenant, owner.user.id, worker.user.id, second]);
  await pool.query("UPDATE users SET name = 'Zhao Wei' WHERE id = $1", [otherTrader.user.id]);

  async function receive(warehouseId, brand, cartons) {
    const order = await api('/orders', { status: 201, token: owner.accessToken, json: {
      warehouseId, supplierId: supplier, customerId: customer, expectedDate: '2026-12-22', lines: [{ productId: product, brand, cartons, qtyPerCarton: 25 }],
    } });
    await api('/orders/' + order.id + '/confirm', { method: 'POST', token: owner.accessToken });
    const receipt = await api('/receipts/confirm', { token: worker.accessToken, json: {
      warehouseId, orderId: order.id, clientOperationId: randomUUID(),
      lines: [{ orderLineId: order.lines[0].id, cartons, unitsPerCarton: 25 }],
    } });
    return { order, receipt, path: '/warehouses/' + warehouseId + '/receipt-reviews/' + receipt.reviewId };
  }
  const held = await receive(warehouse, 'BROWSER-HELD', 16);
  const released = await receive(warehouse, 'BROWSER-RELEASED', 24);
  await api(released.path + '/approve', { token: owner.accessToken,
    json: { expectedRevision: 1, clientOperationId: randomUUID(), approval: approvalDetails() } });
  const returned = await receive(warehouse, 'BROWSER-RETURNED', 8);
  await api(returned.path + '/return', { token: owner.accessToken,
    json: { expectedRevision: 1, clientOperationId: randomUUID(), note: 'Please reconfirm the carton count.' } });
  const lost = await receive(second, 'BROWSER-UNAVAILABLE', 6);
  const reassign = (posting, assigneeId, expectedRevision) => api(posting.path + '/reassign', { token: owner.accessToken,
    json: { assigneeId, expectedRevision, clientOperationId: randomUUID() } });
  await reassign(lost, otherTrader.user.id, 1);
  await pool.query('DELETE FROM memberships WHERE user_id=$1 AND warehouse_id=$2', [otherTrader.user.id, second]);
  await pool.query("UPDATE receipt_review_history SET created_at=now()-interval '3 hours' WHERE review_id=$1", [lost.receipt.reviewId]);
  await pool.query("UPDATE receipt_reviews SET submitted_at=now()-interval '3 hours' WHERE id=$1", [lost.receipt.reviewId]);
  await api('/warehouses/' + second + '/receipt-reviews', { token: trader.accessToken, status: 403 });
  await api('/receipt-reviews/dashboard', { token: trader.accessToken, status: 403 });

  // Extra review rows exercise the dashboard cursor without adding inventory.
  await pool.query(`WITH inserted AS (
    INSERT INTO receipts (tenant_id,warehouse_id,order_id,received_by,receipt_no,status)
    SELECT $1,$2,$3,$4,'RCPT-BROWSER-' || n,'held' FROM generate_series(1, 51) n RETURNING id
  ) INSERT INTO receipt_reviews (tenant_id,warehouse_id,order_id,receipt_id,worker_id,arrived_at,submitted_at,expected_lines,assignee_id)
    SELECT $1,$2,$3,id,$4,now(),now()+interval '1 hour','[]',$5 FROM inserted`,
    [tenant, second, lost.order.id, worker.user.id, owner.user.id]);

  const { launch } = fromServer('puppeteer-core');
  const browser = await launch({
    executablePath: process.env.CHROME_EXECUTABLE || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    headless: true, args: ['--no-sandbox', '--disable-background-networking', '--disable-component-update'],
  });
  // Let Chrome handle Office cookies and Origin headers over a real same-origin connection.
  const gateway = createServer((incoming, outgoing) => {
    if (!incoming.url?.startsWith('/api/v1/')) return outgoing.writeHead(404).end();
    const upstream = proxyRequest(origin + incoming.url, { method: incoming.method, headers: incoming.headers }, response => {
      outgoing.writeHead(response.statusCode, response.headers);
      response.pipe(outgoing);
    });
    upstream.on('error', () => { if (!outgoing.headersSent) outgoing.writeHead(502); outgoing.end(); });
    incoming.pipe(upstream);
  });
  await new Promise(resolve => gateway.listen(0, '127.0.0.1', resolve));
  const browserOrigin = 'http://127.0.0.1:' + gateway.address().port;
  const assets = resolve(process.env.OFFICE_BROWSER_DIST ?? join(__dirname, '../dist'));
  let dashboardCursors = 0;
  let ownerDetailRequests = 0;
  let delayDetail = false;
  let unauthorizedDashboard = false;
  const requests = { dropNext: null, before: null, commands: [] };
  async function pageFor(account, language = 'en', narrow = false) {
    const context = await browser.createBrowserContext();
    const page = await context.newPage();
    await page.setViewport({ width: narrow ? 390 : 1440, height: 900 });
    await page.evaluateOnNewDocument((auth, locale) => {
      if (auth) sessionStorage.setItem('jahez.office.session', JSON.stringify({
        session: { ...auth, expiresAt: Date.now() + 3_600_000 }, lastActivity: Date.now(),
      }));
      localStorage.setItem('jahez.office.language', locale);
    }, account, language);
    await page.setRequestInterception(true);
    page.on('request', async request => {
      const url = new URL(request.url());
      if (url.protocol === 'blob:') return request.continue();
      if (url.origin !== browserOrigin || url.pathname.startsWith('/socket.io/')) return request.abort();
      if (url.pathname.startsWith('/api/v1/auth/office/')) return request.continue();
      if (url.pathname.startsWith('/api/v1/')) {
        // Preserve binary file bytes through Chrome's real HTTP connection.
        if (request.headers()['content-type']?.startsWith('multipart/form-data')) return request.continue();
        const dashboard = url.pathname.endsWith('/receipt-reviews/dashboard');
        if (dashboard && url.searchParams.has('after')) dashboardCursors += 1;
        if (dashboard && account === trader) unauthorizedDashboard = true;
        const detail = /\/warehouses\/[^/]+\/receipt-reviews\/[^/]+$/.test(url.pathname);
        if (detail && account === owner) ownerDetailRequests += 1;
        if (detail && delayDetail) await delay(650);
        const body = request.hasPostData() ? await request.fetchPostData() : undefined;
        if (body && (/\/receipt-reviews\/[^/]+\/(return|resolve|approve|identify)$/.test(url.pathname) ||
          browserChecks && url.pathname === '/api/v1/exports')) {
          requests.commands.push({ path: url.pathname.replace('/api/v1', ''), body: JSON.parse(body) });
        }
        if (requests.before && url.pathname === '/api/v1' + requests.before.path) {
          const before = requests.before;
          requests.before = null;
          try { await before.run(); }
          catch (error) { await request.abort(); console.error(error); return; }
        }
        const response = await fetch(origin + url.pathname + url.search, {
          method: request.method(), body,
          headers: { authorization: request.headers().authorization ?? '', 'user-agent': request.headers()['user-agent'] ?? '',
            'content-type': 'application/json' },
        });
        if (response.ok && requests.dropNext && url.pathname === '/api/v1' + requests.dropNext) {
          requests.dropNext = null;
          await response.arrayBuffer();
          return request.abort();
        }
        const content = Buffer.from(await response.arrayBuffer());
        if (process.env.OFFICE_BROWSER_ARTIFACTS && url.pathname.endsWith('/reassign')) {
          const result = JSON.parse(content);
          console.log('Browser reassignment responded', response.status, result.code ?? result.revision ?? result.message);
        }
        return request.respond({ status: response.status, contentType: response.headers.get('content-type') ?? 'application/json', body: content });
      }
      const file = join(assets, request.isNavigationRequest() ? 'index.html' : url.pathname);
      try {
        return request.respond({ status: 200, contentType: mimeTypes[extname(file)] ?? 'application/octet-stream', body: await readFile(file) });
      } catch { return request.abort(); }
    });
    return page;
  }

  const capture = async (page, name, fullPage = false) => {
    if (process.env.OFFICE_BROWSER_ARTIFACTS) {
      await page.screenshot({ path: join(process.env.OFFICE_BROWSER_ARTIFACTS, 'verified-' + name + '.png'), fullPage });
    }
  };
  const path = (page, value) => page.goto(browserOrigin + value, { waitUntil: 'domcontentloaded' });
  const present = (page, text, selector = 'main') => page.waitForFunction(
    (value, scope) => document.querySelector(scope)?.textContent.includes(value), { timeout: 12_000 }, text, selector,
  ).catch(cause => { throw new Error('Could not find "' + text + '" in ' + selector, { cause }); });
  const click = async (page, label, selector = 'button') => {
    const match = await page.waitForFunction((value, scope) =>
      [...document.querySelectorAll(scope)].find(item => item.textContent.trim() === value && !item.disabled),
    { timeout: 12_000 }, label, selector)
      .catch(cause => { throw new Error('Could not activate "' + label + '"', { cause }); });
    await match.asElement().click();
    await match.dispose();
  };
  const contents = (page, selector = 'main') => page.$eval(selector, element => element.textContent);

  const branches = 'nav button[aria-expanded]';
  const assertCollapsed = async (page, scope = '') => {
    await page.waitForSelector(scope + branches, { visible: true });
    assert.deepEqual(await page.$$eval(scope + branches, buttons =>
      buttons.map(button => [button.getAttribute('aria-expanded'),
        document.getElementById(button.getAttribute('aria-controls')).hidden])),
    [['false', true]]);
  };
  const reviewRoute = '/review-queue';
  const reviewStatus = 'main [role="combobox"][aria-label="Status"]';
  const chooseReviewStatus = async (page, value) => {
    await page.waitForSelector(reviewStatus, { visible: true });
    await page.focus(reviewStatus);
    await page.keyboard.press('Enter');
    await click(page, value, '[role=option]');
    await present(page, value, reviewStatus);
  };
  const quickViews = 'main [role="group"][aria-label="Quick views"]';
  const chooseQuickView = async (page, value) => {
    await click(page, value, quickViews + ' button');
    await present(page, value, quickViews + ' button[aria-pressed="true"]');
    await present(page, 'More statuses', reviewStatus);
  };
  const reviewLink = 'nav a[href="/review-queue"]';
  const receivingLink = 'nav a[href="/receiving"]';
  const assertActiveReviewLink = async page => {
    await page.waitForSelector(reviewLink + '[aria-current="page"]');
    assert.equal(new URL(page.url()).pathname, reviewRoute);
    assert.equal(await page.$eval(receivingLink, node => node.getAttribute('aria-current')), null);
  };
  const quantities = (page, receiptNo) => page.$$eval('tbody tr', (rows, ref) => {
    const row = rows.find(item => item.textContent.includes(ref));
    if (!row) return;
    return ['held', 'released'].map(state => row.querySelector('[data-stock="' + state + '"] dd')?.textContent.trim());
  }, receiptNo);

  const assertNarrowStock = async (page, language) => {
    const separated = await page.$$eval('main ul[aria-label] dl:has([data-stock="held"])', stocks => stocks.length > 0 &&
      stocks.every(stock => {
        const stockBounds = stock.getBoundingClientRect();
        const activityBounds = stock.parentElement.nextElementSibling.getBoundingClientRect();
        return stockBounds.right <= activityBounds.left || activityBounds.right <= stockBounds.left;
      }));
    assert.ok(separated, language + ' stock and last activity do not overlap');
  };

  let stage = 'owner overview, sidebar and review loading';
  const page = await pageFor(owner);
  try {
    if (browserChecks) {
      stage = 'focused Office browser checks';
      await browserChecks({ owner, trader, worker, otherTrader }, { page, pageFor, path, present, click, capture, requests });
      return;
    }
    await path(page, '/?tab=reviews');
    await present(page, 'Cartons in stock');
    await assertCollapsed(page);
    assert.equal(await page.$('nav a[href^="/receiving?"]'), null);
    await present(page, 'Receiving', receivingLink);
    await page.waitForSelector('nav a[aria-label^="Receiving,"]');
    assert.equal(ownerDetailRequests, 0);
    assert.doesNotMatch(await contents(page), /Review queue|Receiving reviews/);
    assert.equal(await page.$eval(reviewLink, el => [...el.childNodes].filter(node => node.nodeType === Node.TEXT_NODE).map(node => node.textContent).join('').trim()), 'Review queue');
    delayDetail = true;
    await page.click(reviewLink);
    await assertActiveReviewLink(page);
    await page.waitForSelector('.record-skeleton', { timeout: 8_000 });
    delayDetail = false;
    await present(page, lost.receipt.receiptNo);
    await present(page, 'Assignee unavailable');
    assert.match(await contents(page), /Ningbo Warehouse/);
    assert.match(await contents(page), /Yiwu Warehouse/);
    assert.ok(await page.$eval('main .table-scroll', table => table.scrollWidth <= table.clientWidth));
    assert.deepEqual(await page.$$eval(quickViews + ' button', buttons => buttons.map(button => button.textContent)),
      ['All reviews', 'Open', 'Unassigned', 'Overdue']);
    assert.equal(await page.$eval(quickViews + ' button[aria-pressed=true]', button => button.textContent), 'All reviews');
    await page.click('[aria-label="Warehouse"]');
    await click(page, 'Yiwu Warehouse', '[role=option]');
    await present(page, released.receipt.receiptNo, 'tbody');
    await click(page, 'Clear filters', 'button.clear-filters');
    await present(page, lost.receipt.receiptNo, 'tbody');
    assert.equal(await page.$('tbody a[aria-label^="Open RCPT-"]'), null);
    await present(page, 'Next step', 'thead');
    await capture(page, 'review-queue-v1-desktop');
    await capture(page, 'owner-dashboard');
    const secondaryLink = await page.$eval(`a[href^="/review-queue/${lost.receipt.reviewId}"]`, link => link.getAttribute('href'));
    assert.equal(secondaryLink, '/review-queue/' + lost.receipt.reviewId + '?warehouseId=' + second);
    await path(page, secondaryLink.replace('/review-queue', '/receiving/reviews') + '&tab=history');
    await present(page, lost.receipt.receiptNo, 'h1');
    assert.equal(new URL(page.url()).pathname, '/review-queue/' + lost.receipt.reviewId);
    assert.equal(new URL(page.url()).searchParams.get('warehouseId'), second);
    assert.equal(new URL(page.url()).searchParams.get('tab'), 'history');
    await page.waitForSelector(reviewLink + '[aria-current="page"]');
    await path(page, reviewRoute);

    stage = 'owner unread filter';
    await api(held.path + '/view', { token: owner.accessToken, json: { expectedRevision: 1, clientOperationId: randomUUID() } });
    await chooseReviewStatus(page, 'Unread');
    await page.waitForFunction((included, excluded) => {
      const content = document.querySelector('tbody')?.textContent;
      return content?.includes(included) && !content.includes(excluded);
    }, { timeout: 12_000 }, returned.receipt.receiptNo, held.receipt.receiptNo);

    stage = 'owner warehouse, overdue and unassigned filters';
    await chooseQuickView(page, 'Overdue');
    await present(page, 'Assignee unavailable');
    assert.equal(await page.$$eval('tbody tr', rows => rows.length), 1);
    await chooseQuickView(page, 'Unassigned');
    await present(page, 'Assignee unavailable');
    await page.waitForSelector('[aria-label="Warehouse"]');

    await page.click('[aria-label="Warehouse"]');
    await click(page, 'Ningbo Warehouse', '[role=option]');
    await present(page, lost.receipt.receiptNo);
    await page.waitForFunction(() => document.querySelectorAll('tbody tr').length === 1);

    stage = 'stale reassignment';
    const reassignMenu = 'tbody button[id="review-actions-' + lost.receipt.reviewId + '"]';
    await page.focus(reassignMenu);
    await page.keyboard.press('Enter');
    await click(page, 'Reassign', '[role=menuitem]');
    await present(page, 'New assignee', '[role=dialog]');
    await page.waitForSelector('[aria-label="New assignee"]');
    await page.click('[aria-label="New assignee"]');
    await click(page, 'owner · Owner', '[role=option]');
    await capture(page, 'reassignment');
    await reassign(lost, null, 2);
    await click(page, 'Reassign', '[role=dialog] button');
    stage = 'stale reassignment response';
    await present(page, 'This review changed.', '[role=alert]');
    stage = 'stale reassignment reload';
    await click(page, 'Reload review');
    await page.waitForFunction(() => !document.querySelector('[role=dialog] [role=alert]'));
    await click(page, 'Reassign', '[role=dialog] button');
    stage = 'stale reassignment submit after reload';
    await page.waitForSelector('[role=dialog]', { hidden: true });
    const current = await api(lost.path, { token: owner.accessToken });
    assert.equal(current.assigneeId, owner.user.id);
    assert.equal(current.revision, 4);

    stage = 'dashboard pagination';
    await chooseQuickView(page, 'Open');
    await present(page, 'RCPT-BROWSER-', 'tbody');
    for (let index = 1; index <= 6; index++) {
      await click(page, 'Next page');
      await present(page, 'Showing reviews ' + (index * 8 + 1));
    }
    await click(page, 'Load more');
    await present(page, 'Showing reviews 49–52', '.table-footer');
    assert.ok(dashboardCursors >= 1);
    assert.equal((await page.$$('tbody tr')).length, 4);
    await click(page, 'Previous page');
    await present(page, 'Showing reviews 41–48', '.table-footer');
    await click(page, 'Clear filters', 'button.clear-filters');
    assert.equal(await page.$eval(quickViews + ' button[aria-pressed=true]', button => button.textContent), 'All reviews');

    stage = 'Catalog routes and keyboard navigation';
    const signedOut = await pageFor(null);
    await path(signedOut, '/catalog/customers');
    await signedOut.waitForSelector('input[name=identifier]');
    await signedOut.type('input[name=identifier]', '0002');
    await signedOut.type('input[name=password]', password);
    await signedOut.click('button[type=submit]');
    await present(signedOut, 'Sample customer', 'tbody');
    assert.equal(new URL(signedOut.url()).pathname, '/catalog/customers');
    await signedOut.browserContext().close();
    const reviewBookmark = await pageFor(null);
    await path(reviewBookmark, '/receiving/reviews/' + held.receipt.reviewId + '?warehouseId=' + warehouse + '&tab=history');
    await reviewBookmark.waitForSelector('input[name=identifier]');
    await reviewBookmark.type('input[name=identifier]', '0002');
    await reviewBookmark.type('input[name=password]', password);
    await reviewBookmark.click('button[type=submit]');
    await present(reviewBookmark, held.receipt.receiptNo, 'h1');
    assert.equal(new URL(reviewBookmark.url()).pathname, '/review-queue/' + held.receipt.reviewId);
    assert.equal(new URL(reviewBookmark.url()).searchParams.get('warehouseId'), warehouse);
    assert.equal(new URL(reviewBookmark.url()).searchParams.get('tab'), 'history');
    await reviewBookmark.browserContext().close();

    await path(page, '/catalog');
    await present(page, 'Products', 'h1');
    assert.equal(new URL(page.url()).pathname, '/catalog/products');
    const catalogLink = kind => 'nav a[href="/catalog/' + kind + '"]';
    await assertCollapsed(page);
    await page.focus(branches + '[data-in-branch]');
    await page.keyboard.press('Enter');
    await page.waitForSelector(catalogLink('customers'), { visible: true });
    await page.focus(catalogLink('customers'));
    await page.keyboard.press('Enter');
    await present(page, 'Sample customer', 'tbody');
    assert.doesNotMatch(await contents(page, 'tbody'), /Sample supplier/);
    await page.type('input[type=search]', 'no matching customer');
    await page.click(catalogLink('suppliers'));
    await present(page, 'Sample supplier', 'tbody');
    assert.equal(await page.$eval('input[type=search]', input => input.value), '');
    await page.reload();
    await present(page, 'Sample supplier', 'tbody');
    await assertCollapsed(page);
    await click(page, 'Catalog', branches);
    await page.waitForSelector(catalogLink('suppliers') + '[aria-current=page]', { visible: true });
    await page.goBack();
    await present(page, 'Sample customer', 'tbody');
    await page.goForward();
    await present(page, 'Sample supplier', 'tbody');
    await click(page, 'Inventory', 'nav a[href="/inventory"]');
    await present(page, 'Inventory', 'h1');
    await page.waitForSelector('nav a[href="/inventory"][aria-current=page]');
    assert.equal(await page.$('nav a[href^="/inventory?"]'), null);
    assert.equal(new URL(page.url()).search, '');
    console.log('PASS Catalog redirect, deep links, data isolation between lists, filter reset, reload, history and sidebar keyboard navigation.');

    stage = 'trader warehouse scope and quantities';
    const traderPage = await pageFor(trader);
    await path(traderPage, '/?tab=reviews');
    await present(traderPage, 'Cartons in stock');
    assert.equal(unauthorizedDashboard, false);
    await path(traderPage, '/receiving');
    await present(traderPage, 'Expected deliveries');
    assert.doesNotMatch(await contents(traderPage), /Review queue/);
    assert.equal(await traderPage.$eval(receivingLink, link => link.getAttribute('aria-current')), 'page');
    await present(traderPage, held.order.orderNo, 'tbody');
    await traderPage.type('input[type=search]', 'no-matching-order');
    await present(traderPage, 'No matching records.', '.record-state');
    const receivingTabs = 'section[aria-label="Receiving"] .list-tab-group button';
    await traderPage.click(receivingTabs + ':nth-child(2)');
    await traderPage.waitForFunction(() => location.search === '?tab=findings');
    await traderPage.click(receivingTabs + ':nth-child(1)');
    await traderPage.waitForFunction(() => location.search === '' &&
      document.querySelector('input[type=search]')?.value === 'no-matching-order');
    await click(traderPage, 'Clear filters', 'button.clear-filters');
    await present(traderPage, held.order.orderNo, 'tbody');
    await traderPage.click('[aria-label="Expected delivery"]');
    await traderPage.waitForSelector('[role=dialog] input[type=date]');
    await traderPage.$$eval('[role=dialog] input[type=date]', inputs => {
      const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
      set.call(inputs[0], '2026-12-23');
      inputs[0].dispatchEvent(new Event('input', { bubbles: true }));
    });
    await traderPage.keyboard.press('Escape');
    await present(traderPage, 'No matching records.', '.record-state');
    await click(traderPage, 'Clear filters', 'button.clear-filters');
    await present(traderPage, held.order.orderNo, 'tbody');
    await capture(traderPage, 'receiving');
    await traderPage.click(reviewLink);
    await assertActiveReviewLink(traderPage);
    await present(traderPage, held.receipt.receiptNo);
    assert.equal(unauthorizedDashboard, false);
    await present(traderPage, released.receipt.receiptNo);
    assert.doesNotMatch(await contents(traderPage), /Ningbo Warehouse|Reassign/);
    await capture(traderPage, 'review-queue');
    assert.deepEqual(await quantities(traderPage, held.receipt.receiptNo), ['16', '0']);
    assert.deepEqual(await quantities(traderPage, released.receipt.receiptNo), ['0', '24']);
    await chooseQuickView(traderPage, 'Returned');
    await present(traderPage, returned.receipt.receiptNo, 'tbody');
    assert.equal((await traderPage.$$('tbody tr')).length, 1);
    await path(traderPage, '/inventory?tab=held');
    await present(traderPage, '24 cartons');
    await traderPage.waitForFunction(() => ['Available to dispatch24 cartons', 'Held for review24 cartons']
      .every(text => [...document.querySelectorAll('main section')].some(section => section.textContent.trim() === text)));
    await present(traderPage, held.receipt.receiptNo);
    assert.doesNotMatch(await contents(traderPage, 'tbody'), new RegExp(released.receipt.receiptNo));
    await capture(traderPage, 'inventory');
    stage = 'Inventory filters, stock actions and receipt links';
    const inventoryTab = index => '.list-tab-group button:nth-child(' + index + ')';
    await traderPage.click(inventoryTab(1));
    await present(traderPage, 'Synthetic item', 'tbody');
    assert.equal(new URL(traderPage.url()).search, '');
    const balanceCells = await traderPage.$$eval('tbody tr:first-child td', cells => cells.map(cell => cell.textContent.trim()));
    assert.equal(balanceCells[4], '24');
    await traderPage.type('input[type=search]', 'ordered-40');
    await present(traderPage, 'Synthetic item', 'tbody');
    await traderPage.type('input[type=search]', '-no-match');
    await present(traderPage, 'No matching records.', '.record-state');
    await click(traderPage, 'Clear filters', 'button.clear-filters');
    await traderPage.click('[aria-label=Supplier]');
    await click(traderPage, 'Sample supplier', '[role=option]');
    await present(traderPage, 'Sample supplier', 'tbody');
    const stockMenu = 'tbody button[id^=stock-actions-]';
    await traderPage.focus(stockMenu);
    await traderPage.keyboard.press('Enter');
    await click(traderPage, 'Adjust stock', '[role=menuitem]');
    await present(traderPage, 'Adjust stock', '[role=dialog]');
    await traderPage.keyboard.press('Escape');
    await traderPage.waitForFunction(selector => document.activeElement === document.querySelector(selector), {}, stockMenu);
    await capture(traderPage, 'inventory-balances');
    await traderPage.click(inventoryTab(3));
    await present(traderPage, released.receipt.receiptNo, 'tbody');
    await traderPage.waitForSelector(inventoryTab(3) + '[aria-pressed=true]');
    assert.match(await traderPage.$eval('main a[href^="/reports"]', link => link.href), /[?&]kind=stock_movements/);
    await traderPage.click(inventoryTab(4));
    await present(traderPage, released.receipt.receiptNo, 'tbody');
    await traderPage.waitForSelector(inventoryTab(4) + '[aria-pressed=true]');
    const lot = 'tbody a[href^="/receipts/"]';
    assert.equal(await traderPage.$eval(lot, link => new URL(link.href).searchParams.get('warehouseId')), warehouse);
    await traderPage.click(lot);
    await present(traderPage, released.receipt.receiptNo, 'h1');

    stage = 'Arabic RTL and Simplified Chinese';
    for (const [language, heading, direction] of [
      ['en', 'Review queue', 'ltr'], ['ar', 'قائمة المراجعة', 'rtl'], ['zh-Hans', '待审核收货', 'ltr'],
    ]) {
      const localized = await pageFor(trader, language, true);
      await path(localized, '/receiving?tab=reviews');
      await present(localized, heading, 'h1');
      await present(localized, held.receipt.receiptNo);
      assert.equal(new URL(localized.url()).pathname, reviewRoute);
      const layout = await localized.evaluate(() => [document.documentElement.dir,
        document.documentElement.scrollWidth <= window.innerWidth]);
      assert.deepEqual(layout, [direction, true]);
      await localized.click('header button[aria-haspopup=dialog]');
      const drawer = '[role=dialog] ';
      await assertCollapsed(localized, drawer);
      const singleLine = await localized.$eval(drawer + reviewLink, el => {
        const label = [...el.childNodes].find(node => node.nodeType === Node.TEXT_NODE && node.textContent.trim());
        const range = document.createRange();
        range.selectNodeContents(label);
        return range.getClientRects().length === 1 && el.scrollWidth <= el.clientWidth;
      });
      assert.ok(singleLine, language + ' review queue fits on one line');
      assert.equal(await localized.$(drawer + 'a[href="/trash"]'), null);
      const catalogBranch = await localized.$$(drawer + branches);
      await catalogBranch[0].click();
      await localized.click(drawer + catalogLink('customers'));
      await localized.waitForSelector('[role=dialog]', { hidden: true });
      await present(localized, 'Sample customer', 'tbody');
      stage = 'Inventory mobile cards and sidebar ' + language;
      await localized.setViewport({ width: 320, height: 800 });
      await localized.click('header button[aria-haspopup=dialog]');
      await localized.click(drawer + 'a[href="/inventory"]');
      await localized.waitForSelector('[role=dialog]', { hidden: true });
      await localized.waitForSelector(inventoryTab(1), { visible: true });
      assert.ok(await localized.$eval('header', header => header.clientHeight <= 80), language + ' compact Office header');
      for (const index of [1, 2, 3, 4]) {
        await localized.click(inventoryTab(index));
        await localized.waitForSelector(inventoryTab(index) + '[aria-pressed=true]');
        await localized.waitForSelector('main ul[aria-label] > li');
        assert.equal(await localized.$('main table'), null);
        assert.ok(await localized.evaluate(() => document.documentElement.scrollWidth <= innerWidth), language + ' Inventory tab ' + index);
        if (index === 1) {
          assert.equal(await localized.$eval('main li .product-identity .secondary-line', model => getComputedStyle(model).display), 'block');
          if (language === 'en') await capture(localized, 'inventory-mobile', true);
        }
      }
      stage = 'Receiving and Review queue cards ' + language;
      await path(localized, '/receiving');
      await present(localized, held.order.orderNo, 'main ul');
      assert.equal(await localized.$('main table'), null);
      assert.ok(await localized.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
      if (language === 'en') await capture(localized, 'receiving-mobile', true);
      await path(localized, '/receiving/reviews');
      await present(localized, held.receipt.receiptNo, 'main ul');
      assert.equal(new URL(localized.url()).pathname, reviewRoute);
      assert.equal(await localized.$('main table'), null);
      assert.ok(await localized.evaluate(() => document.documentElement.scrollWidth <= innerWidth));
      await assertNarrowStock(localized, language);
      if (language === 'en') await capture(localized, 'review-queue-mobile', true);
      await localized.browserContext().close();
    }
    stage = 'owner narrow Review Queue';
    for (const language of ['en', 'ar', 'zh-Hans']) {
      const narrowOwner = await pageFor(owner, language, true);
      await path(narrowOwner, reviewRoute);
      await narrowOwner.waitForSelector('main ul[aria-label] li [data-stock="held"]');
      assert.equal(await narrowOwner.$('main table'), null);
      assert.ok(await narrowOwner.evaluate(() => document.documentElement.scrollWidth <= innerWidth), language);
      await assertNarrowStock(narrowOwner, language);
      await capture(narrowOwner, 'review-queue-v1-narrow-' + language);
      await narrowOwner.browserContext().close();
    }
    await path(page, reviewRoute);
    await present(page, 'Review queue', 'h1');
    stage = 'owner released quantity and empty filter';
    await chooseReviewStatus(page, 'Approved');
    await present(page, released.receipt.receiptNo, 'tbody');
    assert.equal((await page.$$('tbody tr')).length, 1);
    assert.deepEqual(await quantities(page, released.receipt.receiptNo), ['0', '24']);
    await page.waitForSelector('[aria-label="Warehouse"]');

    await page.click('[aria-label="Warehouse"]');
    await click(page, 'Ningbo Warehouse', '[role=option]');
    await present(page, 'No matching records.', '.record-state');
    assert.equal((await page.$$('tbody tr')).length, 0);
    console.log('PASS review-queue browser: overview, sidebar, shared route, owner and trader scope, quantities, unavailable assignee, stale recovery, cursor pagination, loading and empty states, Arabic RTL and Simplified Chinese.');
    stage = 'review detail and correction';
    await checkReviewCorrectionBrowser(api, fixture, { owner, trader, worker, otherTrader }, {
      pageFor, path, present, click, capture, requests,
      disableReview: warehouseId => pool.query('UPDATE warehouses SET receipt_review_enabled=false WHERE id=$1', [warehouseId]),
    }, pool);
    stage = 'receipt approval';
    await pool.query('UPDATE warehouses SET receipt_review_enabled=true WHERE id=$1', [warehouse]);
    await checkReceiptApprovalBrowser(api, fixture, { owner, trader, worker }, {
      pageFor, path, present, click, capture, requests,
    }, pool);
  } catch (error) {
    if (process.env.OFFICE_BROWSER_ARTIFACTS) await capture(page, 'browser-failure');
    throw new Error(stage + ': ' + error.message, { cause: error });
  } finally {
    try { await Promise.race([browser.close(), delay(4_000, { ref: false })]); }
    finally {
      browser.process()?.kill();
      gateway.closeAllConnections();
      await new Promise(resolve => gateway.close(resolve));
    }
  }
}

module.exports = { checkReviewQueueBrowser };
