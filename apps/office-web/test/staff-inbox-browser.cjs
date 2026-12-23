const assert = require('node:assert/strict');
const { randomUUID, randomBytes } = require('node:crypto');
const { createServer, request } = require('node:http');
const { readFile } = require('node:fs/promises');
const { createRequire } = require('node:module');
const { resolve, join, extname } = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');

const fromServer = createRequire(resolve(__dirname, '../../server/package.json'));
const mime = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.png': 'image/png', '.woff2': 'font/woff2' };

async function checkStaffInboxBrowser(api, upstream, fixture, pool) {
  const { warehouse, unassigned: second, supplier, customer, product, password } = fixture;
  const [owner, trader, worker] = await Promise.all(['0001', '0002', '0003'].map(phone =>
    api('/auth/login', { status: 201, json: { phone, password } })));
  const token = owner.accessToken;
  const tenant = owner.user.tenantId;
  await pool.query("UPDATE warehouses SET name=CASE WHEN id=$1 THEN 'Yiwu Warehouse' ELSE 'Ningbo Warehouse' END, receipt_review_enabled=true WHERE id IN ($1,$2)", [warehouse, second]);
  await pool.query('INSERT INTO memberships (tenant_id,user_id,warehouse_id) SELECT $1,id,$2 FROM users WHERE id=ANY($3::uuid[])',
    [tenant, second, [owner.user.id, trader.user.id, worker.user.id]]);
  async function receive(scope, cartons = 8) {
    const order = await api('/orders', { token, status: 201, json: {
      warehouseId: scope, supplierId: supplier, customerId: customer, lines: [{ productId: product, cartons: 10, qtyPerCarton: 10 }],
    } });
    await api('/orders/' + order.id + '/confirm', { token, method: 'POST' });
    const receipt = await api('/receipts/confirm', { token: worker.accessToken, json: {
      warehouseId: scope, orderId: order.id, clientOperationId: randomUUID(),
      lines: [{ orderLineId: order.lines[0].id, cartons, unitsPerCarton: 10 }],
    } });
    return { receipt, review: '/warehouses/' + scope + '/receipt-reviews/' + receipt.reviewId };
  }
  const seeded = await receive(warehouse);
  const older = await pool.query(`INSERT INTO staff_notifications
    (tenant_id,warehouse_id,review_id,revision,recipient_id,recipient_role,kind,created_at)
    SELECT $1,$2,$3,sequence+10,$4,'owner','overdue', now()-interval '10 seconds'*sequence
    FROM generate_series(1,32) sequence RETURNING id`, [tenant, warehouse, seeded.receipt.reviewId, owner.user.id]);
  const assets = resolve(process.env.OFFICE_BROWSER_DIST ?? join(__dirname, '../dist'));
  const requests = [];
  const sockets = new Set();
  let socketOffline = false;
  const gateway = createServer(async (req, res) => {
    const url = new URL(req.url, 'http://localhost');
    if (url.pathname.startsWith('/api/v1/') || url.pathname === '/socket.io/') {
      if (url.pathname === '/socket.io/' && socketOffline) { res.writeHead(503).end(); return; }
      requests.push([req.method, url.pathname + url.search]);
      const proxy = request(upstream + req.url, { method: req.method, headers: req.headers }, reply => {
        res.writeHead(reply.statusCode, reply.headers);
        reply.pipe(res);
      });
      proxy.on('error', () => { if (!res.headersSent) res.writeHead(502); res.end(); });
      req.pipe(proxy);
      return;
    }
    if (url.pathname === '/test-push-probe.txt') { res.writeHead(200, { 'Content-Type': 'text/plain' }).end('Synthetic push probe'); return; }
    const file = join(assets, extname(url.pathname) ? url.pathname : 'index.html');
    try {
      const body = await readFile(file);
      res.writeHead(200, { 'Content-Type': mime[extname(file)] ?? 'application/octet-stream' }).end(body);
    } catch { res.writeHead(404).end(); }
  });
  gateway.on('upgrade', (req, downstream, buffered) => {
    if (socketOffline || !req.url.startsWith('/socket.io/')) { downstream.destroy(); return; }
    downstream.on('error', () => downstream.destroy());
    const proxy = request(upstream + req.url, { method: req.method, headers: req.headers });
    proxy.on('upgrade', (reply, socket, head) => {
      sockets.add(socket);
      socket.on('error', () => socket.destroy());
      socket.once('close', () => { sockets.delete(socket); downstream.destroy(); });
      downstream.once('close', () => socket.destroy());
      downstream.write('HTTP/1.1 101 Switching Protocols\r\n' + Object.entries(reply.headers).map(([name,value]) => name + ': ' + value).join('\r\n') + '\r\n\r\n');
      if (head.length) downstream.write(head);
      if (buffered.length) socket.write(buffered);
      downstream.pipe(socket).pipe(downstream);
    });
    proxy.on('error', () => downstream.destroy());
    proxy.end();
  });
  await new Promise(resolve => gateway.listen(0, '127.0.0.1', resolve));
  const origin = 'http://127.0.0.1:' + gateway.address().port;
  const { launch } = fromServer('puppeteer-core');
  const browser = await launch({
    executablePath: process.env.CHROME_EXECUTABLE || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    headless: true, args: ['--no-sandbox', '--disable-background-networking', '--disable-component-update'],
  });

  const go = (page, path) => page.goto(origin + path, { waitUntil: 'domcontentloaded' });
  const text = (page, label, selector = 'main') => page.waitForFunction(
    (label, selector) => document.querySelector(selector)?.textContent.includes(label), {timeout: 10_000}, label, selector);
  const click = async (page, label, selector = 'button') => {
    const match = await page.waitForFunction((label, selector) => [...document.querySelectorAll(selector)]
      .find(node => node.textContent.trim() === label && !node.disabled), { timeout: 10_000 }, label, selector);
    await match.asElement().click();
  };
  const capture = (page, name) => process.env.OFFICE_BROWSER_ARTIFACTS
    ? page.screenshot({path: join(process.env.OFFICE_BROWSER_ARTIFACTS, name + '.png'), fullPage: true}) : undefined;
  const bellInboxLink = '[role=dialog] a[href="/inbox"]';
  const composePickers = '[role=dialog] [role=combobox]';
  async function checkComposeLayout(page, title) {
    await click(page, title, 'main .workspace-heading button');
    await page.waitForSelector(composePickers, { visible: true });
    const layout = await page.$$eval(composePickers, pickers => {
      const bounds = pickers.map(picker => picker.getBoundingClientRect());
      const icons = pickers.map(picker => picker.parentElement.querySelector('svg').getBoundingClientRect());
      const heading = document.querySelector('.office-dialog-heading h2');
      const headingIcon = heading.querySelector('svg').getBoundingClientRect();
      const submit = document.querySelector('[role=dialog] button[type=submit]');
      const submitIcon = submit.querySelector('svg').getBoundingClientRect();
      return {
        aligned: bounds.length === 2 && bounds[0].top === bounds[1].top && bounds[0].width === bounds[1].width &&
          bounds[0].height === bounds[1].height,
        fieldIcons: icons.every((icon, i) => icon.width === 16 && icon.height === 16 &&
          icon.left >= bounds[i].left && icon.right <= bounds[i].right && icon.top >= bounds[i].top && icon.bottom <= bounds[i].bottom),
        actionIcons: getComputedStyle(heading).display === 'flex' && headingIcon.width >= 18 && submitIcon.width === 16,
        actionsVisible: submit.getBoundingClientRect().bottom <= innerHeight,
      };
    });
    assert.deepEqual(layout, { aligned: true, fieldIcons: true, actionIcons: true, actionsVisible: true });
  }
  const profileTrigger = 'header button[data-profile-menu]';
  const ownerShortcuts = ['/settings', '/settings?tab=users', '/settings?tab=preferences', '/settings?tab=receiving'];
  async function openProfileMenu(page, expected) {
    await page.focus(profileTrigger);
    await page.keyboard.press('Enter');
    await page.waitForSelector('[role=menu] a[role=menuitem]');
    assert.deepEqual(await page.$$eval('[role=menu] a[role=menuitem]', links => links.map(link => link.getAttribute('href'))), expected);
    assert.ok(await page.$eval('[role=menu]', menu => {
      const { left, right } = menu.getBoundingClientRect();
      return left >= 0 && right <= innerWidth && [...menu.querySelectorAll('a')].every(link => getComputedStyle(link).textDecorationLine === 'none');
    }));
  }
  async function checkHeader(page, labels) {
    assert.ok(await page.$eval('header', header => {
      const visible = [...header.querySelectorAll('button, a')].map(control => control.getBoundingClientRect()).filter(rect => rect.width > 0);
      return visible.every(rect => rect.left >= 0 && rect.right <= innerWidth && rect.height >= 44) &&
        visible.every((rect, index) => visible.every((other, i) =>
          index === i || rect.right <= other.left + 1 || other.right <= rect.left + 1));
    }), 'Header controls should be visible, aligned and separate');
    const controls = labels.map(label => 'header button[aria-label="' + label + '"]');
    assert.ok(await page.$eval(profileTrigger, button => {
      const avatar = button.querySelector('span');
      return getComputedStyle(avatar).borderTopColor === 'rgb(8, 127, 91)' && !!avatar.textContent.trim();
    }), 'Profile should show the green ring and initials fallback');
    assert.ok(await page.$eval(controls[1], button => {
      const style = getComputedStyle(button);
      return style.backgroundColor === 'rgba(0, 0, 0, 0)' && style.borderTopWidth === '0px';
    }), 'Language should use an unboxed trigger');
    for (const control of controls) {
      await page.focus(control);
      await page.keyboard.press('Enter');
      await page.waitForSelector('[role=menu]');
      assert.equal(await page.$eval('[role=menu]', menu => {
        const { left, right } = menu.getBoundingClientRect();
        return left >= 0 && right <= innerWidth;
      }), true);
      await page.waitForSelector('[role=menuitemradio][aria-checked="true"]');
      await page.keyboard.press('Escape');
      await page.waitForFunction(selector => document.activeElement.matches(selector), {}, control);
    }
    await openProfileMenu(page, ownerShortcuts);
    await page.keyboard.press('Escape');
    await page.waitForFunction(selector => document.activeElement.matches(selector), {}, profileTrigger);
  }
  async function signIn(page, phone) {
    await page.waitForSelector('input[name=identifier]');
    await page.type('input[name=identifier]', phone);
    await page.type('input[type=password]', password);
    await page.click('button[type=submit]');
    await page.waitForSelector('header button[data-notification-bell]');
  }
  async function makePage(locale = 'en', narrow = false, permission = 'denied') {
    const context = await browser.createBrowserContext();
    const page = await context.newPage();
    await page.setViewport({ width: narrow ? 390 : 1440, height: 850 });
    await page.evaluateOnNewDocument((locale, permission) => {
      localStorage.setItem('jahez.office.language', locale);
      if (permission === 'denied') {
        Object.defineProperty(Notification, 'permission', { get: () => window.testPermission ?? 'default' });
        Notification.requestPermission = async () => (window.testPermission = 'denied');
      }
    }, locale, permission);
    return { page, context };
  }

  let stage = 'owner sign-in and pagination';
  const { page } = await makePage();
  try {
    await go(page, '/sign-in');
    await signIn(page, '0001');
    const initialSessions = await api('/auth/sessions', { token });
    const install = await page.evaluate(() => localStorage.getItem('jahez.office.installation'));
    assert.match(install, /^[a-f0-9-]{36}$/);
    assert.ok(initialSessions.some(item => item.deviceId === install));
    stage = 'desktop header menus and selections';
    const headerWarehouse = 'header button[aria-label="Switch warehouse"]';
    await page.waitForSelector(headerWarehouse);
    await checkHeader(page, ['Switch warehouse', 'Display language']);
    for (const path of [...ownerShortcuts.slice(1), ownerShortcuts[0]]) {
      await openProfileMenu(page, ownerShortcuts);
      await page.click('[role=menuitem][href="' + path + '"]');
      await page.waitForSelector('main nav a[href="' + path + '"][aria-current="page"]');
    }
    await text(page, 'Profile details');
    await page.click(headerWarehouse);
    await click(page, 'Ningbo Warehouse', '[role=menuitemradio]');
    await text(page, 'Ningbo Warehouse', headerWarehouse);
    await page.click(headerWarehouse);
    await click(page, 'Yiwu Warehouse', '[role=menuitemradio]');
    await text(page, 'Yiwu Warehouse', headerWarehouse);
    await page.click('header button[aria-label="Display language"]');
    await click(page, 'العربية', '[role=menuitemradio]');
    await page.waitForFunction(() => document.dir === 'rtl');
    assert.equal((await api('/auth/workspace', { token })).language, 'ar');
    await page.click('header button[aria-label="لغة العرض"]');
    await click(page, 'English', '[role=menuitemradio]');
    await page.waitForFunction(() => document.documentElement.lang === 'en');
    await api('/auth/workspace', { method: 'PATCH', token, json: { language: null } });

    stage = 'owner inbox navigation and pagination';
    const sidebarInbox = 'aside nav a[href="/inbox"]';
    await page.waitForSelector(sidebarInbox + '[aria-label^="Notifications, "]');
    assert.equal(await page.$eval('aside nav a[href="/trash"]', link => link.parentElement.querySelector('h2').textContent), 'Other');
    await page.click(sidebarInbox);
    await page.waitForSelector(sidebarInbox + '[aria-current="page"]');
    async function openBellInbox(target) {
      await target.click('header button[data-notification-bell]');
      await target.waitForSelector(bellInboxLink, { visible: true });
      assert.ok(await target.$$('[role=dialog] a[href^="/inbox?notification="]').then(links => links.length <= 4));
      await click(target, 'View all notifications', bellInboxLink);
    }
    await openBellInbox(page);
    await text(page, 'Overdue review');
    await click(page, 'Load older notifications');
    await page.waitForFunction(() => document.querySelectorAll('main li').length === 33);
    assert.equal(new Set(await page.$$eval('main li a', links => links.map(link => link.href))).size, 33);
    assert.ok(requests.some(([,url]) => url.includes('/staff/inbox?after=')));
    await click(page, 'Enable notifications');
    await text(page, 'Blocked by browser');
    assert.equal(requests.filter(([method,url]) => method === 'PUT' && url.endsWith('/staff/push')).length, 0);
    await capture(page, 'staff-inbox-owner');

    stage = 'owner settings and cross-warehouse assigned trader';
    const settings = '/warehouses/' + second + '/staff-review-settings';
    assert.deepEqual(await api(settings, { token }), { primaryReviewerId: null, unreadMinutes: 30, escalationMinutes: 120 });
    await api(settings, { token: trader.accessToken, status: 403 });
    await go(page, '/settings?tab=receiving-notifications');
    await text(page, 'Primary reviewer');
    const pickers = '[aria-labelledby="receiving-notifications-heading"] form [role=combobox]';
    await page.waitForSelector(pickers);
    const pickerBounds = () => page.$$eval(pickers, nodes => nodes.map(node => {
      const { x, y, width, height } = node.getBoundingClientRect();
      return { x, y, width, height };
    }));
    const [warehouseField, reviewerField] = await pickerBounds();
    assert.equal(warehouseField.y, reviewerField.y);
    assert.equal(warehouseField.height, reviewerField.height);
    assert.equal(warehouseField.width, reviewerField.width);
    const desktop = page.viewport();
    await page.setViewport({ width: 390, height: 844 });
    const [mobileWarehouse, mobileReviewer] = await pickerBounds();
    assert.equal(mobileWarehouse.x, mobileReviewer.x);
    assert.equal(mobileWarehouse.width, mobileReviewer.width);
    assert.ok(mobileWarehouse.y + mobileWarehouse.height < mobileReviewer.y);
    await capture(page, 'staff-settings-mobile');
    await page.setViewport(desktop);
    const warehousePicker = pickers + '[aria-label="Warehouse"]';
    const reviewerPicker = pickers + '[aria-label="Primary reviewer"]';
    await page.focus(warehousePicker);
    await page.keyboard.press('Enter');
    await click(page, 'Ningbo Warehouse', '[role=option]');
    await page.waitForSelector(reviewerPicker);
    await page.click(reviewerPicker);
    await click(page, trader.user.name + ' · Trader · 0002', '[role=option]');
    await click(page, 'Save changes');
    await text(page, 'Receiving notification settings saved.');
    assert.deepEqual(await api(settings, { token }), { primaryReviewerId: trader.user.id, unreadMinutes: 30, escalationMinutes: 120 });
    await capture(page, 'staff-settings-owner');
    await page.click(reviewerPicker);
    await click(page, 'Unassigned', '[role=option]');
    const durations = await page.$$('main form input[inputmode=numeric]');
    for (const [index, value] of ['45', '180'].entries()) {
      await durations[index].click({clickCount:3});
      await page.keyboard.press('Backspace');
      await durations[index].type(value);
    }
    await click(page, 'Save changes');
    await text(page, 'Receiving notification settings saved.');
    assert.deepEqual(await api(settings, { token }), { primaryReviewerId: null, unreadMinutes: 45, escalationMinutes: 180 });
    await api(settings, { token, method: 'PUT', json: { primaryReviewerId: trader.user.id, unreadMinutes: 30, escalationMinutes: 120 } });


    const { page: other } = await makePage();
    await go(other, '/sign-in');
    await signIn(other, '0002');
    await go(other, '/settings?tab=receiving-notifications');
    await text(other, 'Profile details');
    assert.equal(await other.$(pickers), null);
    await openProfileMenu(other, ['/settings', '/settings?tab=preferences']);
    await other.keyboard.press('Escape');
    await go(other, '/inbox');
    await text(other, 'No notifications yet.');
    assert.equal(await other.$('aside nav a[href="/trash"]'), null);
    await other.waitForFunction(() => document.querySelector('.live-status')?.dataset.connected === 'true');

    stage = 'separate inbox open and issue view over live socket';
    const cross = await receive(second);
    const first = await api(cross.review, { token });
    const issue = first.issues[0];
    const returned = await api(cross.review + '/return', { token, json: {
      expectedRevision: first.revision, clientOperationId: randomUUID(), issueId: issue.id, note: 'Please confirm the shortage.',
    } });
    await api(cross.review + '/reply', { token: worker.accessToken, json: {
      expectedRevision: returned.revision, clientOperationId: randomUUID(), issueId: issue.id, note: 'Eight cartons confirmed.',
    } });
    await text(other, 'Worker replied');
    const notices = (await api('/staff/inbox', { token: trader.accessToken })).items;
    const reply = notices.find(item => item.kind === 'replied');
    assert.equal(reply.warehouseId, second);
    assert.equal(reply.issueId, issue.id);
    assert.equal(reply.openedAt, null);
    await api('/staff/inbox/' + reply.id, { token, status: 404 });
    const getReview = () => api(cross.review, { token: trader.accessToken });
    const before = await getReview();
    assert.equal(before.viewedAt, null);
    assert.equal(before.issues[0].viewedAt, null);
    const signal = { id: reply.id, tenant_id: tenant, warehouse_id: second, recipient_id: trader.user.id, recipient_role: 'trader' };
    for (let i = 0; i < 2; i++) await pool.query("SELECT pg_notify('jahez_staff_inbox', $1)", [JSON.stringify(signal)]);
    await other.waitForSelector('a[href="/inbox?notification=' + reply.id + '"]');
    assert.equal(await other.$$('a[href="/inbox?notification=' + reply.id + '"]').then(nodes => nodes.length), 1);
    await other.focus('a[href="/inbox?notification=' + reply.id + '"]');
    await other.keyboard.press('Enter');
    await text(other, 'Eight cartons confirmed.');
    const url = new URL(other.url());
    assert.equal(url.searchParams.get('warehouseId'), second);
    assert.equal(url.searchParams.get('issue'), issue.id);
    const notice = await api('/staff/inbox/' + reply.id, { token: trader.accessToken });
    assert.ok(notice.openedAt);
    for (let i = 0; i < 15; i++) {
      if ((await getReview()).issues[0].viewedAt) break;
      await delay(150);
    }
    assert.ok((await getReview()).issues[0].viewedAt);
    assert.ok(requests.some(([method, url]) => method === 'PATCH' && url.endsWith('/' + reply.id + '/open')));
    assert.ok(requests.some(([method, url]) => method === 'POST' && url.endsWith(cross.review + '/view')));

    stage = 'reconnect catch-up and stale alert fallback';
    await go(other, '/inbox');
    socketOffline = true;
    for (const socket of sockets) socket.destroy();
    await other.waitForFunction(() => document.querySelector('.live-status')?.dataset.connected === 'false');
    const catchUp = await pool.query(`INSERT INTO staff_notifications
      (tenant_id,warehouse_id,review_id,revision,recipient_id,recipient_role,kind)
      VALUES ($1,$2,$3,99,$4,'trader','unread') RETURNING id`, [tenant, second, cross.receipt.reviewId, trader.user.id]);
    socketOffline = false;
    await text(other, 'Unread review reminder');
    assert.ok(await other.$('a[href="/inbox?notification=' + catchUp.rows[0].id + '"]'));
    const foreground = await pool.query(`INSERT INTO staff_notifications
      (tenant_id,warehouse_id,review_id,revision,recipient_id,recipient_role,kind)
      VALUES ($1,$2,$3,100,$4,'trader','overdue') RETURNING id`, [tenant, second, cross.receipt.reviewId, trader.user.id]);
    await other.evaluate(() => document.dispatchEvent(new Event('visibilitychange')));
    await other.waitForSelector('a[href="/inbox?notification=' + foreground.rows[0].id + '"]');
    await pool.query('DELETE FROM memberships WHERE warehouse_id=$1 AND user_id=$2', [second, trader.user.id]);
    await go(other, '/inbox?notification=' + reply.id);
    await text(other, 'This notification is unavailable for your current account.');
    assert.equal(await other.$('a[href="/inbox?notification=' + reply.id + '"]'), null);

    stage = 'narrow languages and switching account';
    for (const [locale, title, direction, send, labels] of [
      ['en', 'Notifications', 'ltr', 'Send notification', ['Switch warehouse', 'Display language']],
      ['ar', 'الإشعارات', 'rtl', 'إرسال إشعار', ['تبديل المستودع', 'لغة العرض']],
      ['zh-Hans', '通知', 'ltr', '发送通知', ['切换仓库', '显示语言']],
    ]) {
      const { page: narrow, context } = await makePage(locale, true);
      await go(narrow, '/inbox?notification=' + randomUUID());
      await signIn(narrow, '0001');
      await text(narrow, title, 'main h1');
      assert.deepEqual(await narrow.evaluate(() => [document.documentElement.dir, document.documentElement.scrollWidth <= innerWidth]), [direction,true]);
      await capture(narrow, 'staff-inbox-' + locale);
      await narrow.setViewport({ width: 320, height: 375 });
      await checkHeader(narrow, labels);
      await checkComposeLayout(narrow, send);
      await capture(narrow, 'notification-compose-' + locale);
      await narrow.keyboard.press('Escape');
      await narrow.waitForSelector('[role=dialog]', { hidden: true });
      assert.equal(await narrow.evaluate(() => document.activeElement?.textContent), send);
      await narrow.click('header button[data-notification-bell]');
      await narrow.waitForSelector(bellInboxLink, { visible: true });
      assert.equal(await narrow.$eval(bellInboxLink, link => {
        const { top, bottom } = link.getBoundingClientRect();
        return top >= 0 && bottom <= innerHeight;
      }), true);
      await narrow.keyboard.press('Escape');
      const drawerTrigger = 'header button[aria-haspopup="dialog"]:not([data-notification-bell])';
      const drawerNav = '[role=dialog] nav';
      const drawerInbox = drawerNav + ' a[href="/inbox"]';
      const drawerSettings = drawerNav + ' a[href="/settings"]';
      await narrow.click(drawerTrigger);
      await narrow.waitForSelector(drawerSettings);
      assert.deepEqual(await narrow.$eval(drawerSettings, settings => {
        const signOut = settings.parentElement.querySelector('button');
        const links = settings.parentElement.previousElementSibling;
        const settingsRect = settings.getBoundingClientRect();
        const buttonRect = signOut.getBoundingClientRect();
        return {
          sameRow: settingsRect.top === buttonRect.top && settingsRect.bottom === buttonRect.bottom,
          inlineEnd: document.dir === 'rtl' ? buttonRect.right <= settingsRect.left : buttonRect.left >= settingsRect.right,
          pinned: buttonRect.bottom <= innerHeight && links.scrollHeight > links.clientHeight,
        };
      }), { sameRow: true, inlineEnd: true, pinned: true });
      await narrow.click(drawerInbox);
      await narrow.waitForSelector(drawerNav, { hidden: true });
      if (locale === 'en') {
        await narrow.click(drawerTrigger);
        await narrow.click(drawerSettings + ' + button');
        await narrow.waitForFunction(() => location.pathname === '/sign-in');
      }
      await context.close();
    }
    await page.focus('aside nav a[href="/settings"] + button[aria-label="Sign out"]');
    await page.keyboard.press('Enter');
    await page.waitForFunction(() => location.pathname === '/sign-in');
    await signIn(page, '0002');
    assert.equal(await page.evaluate(() => localStorage.getItem('jahez.office.installation')), install);
    await go(page, '/inbox?notification=' + older.rows[0].id);
    await text(page, 'This notification is unavailable for your current account.');
    await text(page, 'No notifications yet.');
    assert.ok(await page.evaluate(() => JSON.parse(sessionStorage.getItem('jahez.office.session')).session.user.id) === trader.user.id);
    stage = 'synthetic subscription and service worker with Office page closed';
    const { page: pushPage, context: pushContext } = await makePage('en', false, 'native');
    await pushContext.overridePermissions(origin, ['notifications']);
    await pushPage.evaluateOnNewDocument((p256dh, auth) => {
      const key = 'test.push.subscription';
      function load() {
        const record = JSON.parse(localStorage.getItem(key) ?? 'null');
        return record && {
          expirationTime: record.expires,
          options: { applicationServerKey: new Uint8Array(record.key).buffer },
          toJSON: () => ({ endpoint: record.endpoint, keys: { p256dh, auth } }),
          unsubscribe: async () => { localStorage.removeItem(key); return true; },
        };
      }
      PushManager.prototype.getSubscription = async () => load();
      PushManager.prototype.subscribe = async function({ applicationServerKey }) {
        localStorage.setItem(key, JSON.stringify({
          endpoint: 'https://fcm.googleapis.com/fcm/send/synthetic-' + crypto.randomUUID(),
          expires: Date.now() + 3600000, key: Array.from(new Uint8Array(applicationServerKey)),
        }));
        return load();
      };
    }, randomBytes(65).toString('base64url'), randomBytes(16).toString('base64url'));
    await go(pushPage, '/sign-in');
    await signIn(pushPage, '0001');
    await openBellInbox(pushPage);
    stage = 'enabling the synthetic browser subscription';
    await click(pushPage, 'Enable notifications');
    await text(pushPage, 'Enabled on this browser');
    const pushState = () => pushPage.evaluate(() => ({
      sessionId: JSON.parse(sessionStorage.getItem('jahez.office.session')).session.sessionId,
      installationId: localStorage.getItem('jahez.office.installation'),
    }));
    const bound = await pushState();
    async function recordedBinding() {
      const { rows } = await pool.query(`SELECT b.installation_id, b.target->>'endpoint' AS endpoint, b.expires_at
        FROM staff_push_bindings b WHERE b.session_id=$1 AND b.target IS NOT NULL`, [bound.sessionId]);
      return rows[0];
    }
    const firstBinding = await recordedBinding();
    assert.equal(firstBinding.installation_id, bound.installationId);
    assert.ok(firstBinding.expires_at > new Date());
    await pushPage.evaluate(() => {
      const key = 'test.push.subscription';
      const expired = JSON.parse(localStorage.getItem(key));
      expired.expires = Date.now() - 1000;
      localStorage.setItem(key, JSON.stringify(expired));
      document.dispatchEvent(new Event('visibilitychange'));
    });
    let rotated;
    for (let i=0;i<30;i++) {
      rotated = await recordedBinding();
      if (rotated && rotated.endpoint !== firstBinding.endpoint) break;
      await delay(100);
    }
    assert.notEqual(rotated.endpoint, firstBinding.endpoint);
    const observer = await pushContext.newPage();
    await go(observer, '/test-push-probe.txt');
    const devtools = await observer.createCDPSession();
    const registration = new Promise(resolve => {
      devtools.on('ServiceWorker.workerRegistrationUpdated', ({ registrations }) => {
        const record = registrations.find(item => item.scopeURL === origin + '/' && !item.isDeleted);
        if (record) resolve(record.registrationId);
      });
    });
    await devtools.send('ServiceWorker.enable');
    const registrationId = await Promise.race([registration, delay(5000).then(() => { throw new Error('No service worker registration'); })]);
    stage = 'waiting for native service worker notification from simulated push';
    await pushPage.close();
    const opaqueId = older.rows[0].id;
    await devtools.send('ServiceWorker.deliverPushMessage', {
      origin, registrationId, data: JSON.stringify({notificationId:opaqueId, title:'PRIVATE', body:'PRIVATE', recipient:'PRIVATE'}),
    });
    await observer.waitForFunction(async id => {
      const notice = (await (await navigator.serviceWorker.ready).getNotifications({tag:'jahez-staff-' + id}))[0];
      return notice?.title === 'Jahez' && notice.body === 'You have a warehouse update.' &&
        JSON.stringify(notice.data) === JSON.stringify({notificationId:id});
    }, {timeout:5000}, opaqueId);
    stage = 'cleaning up synthetic browser push on account switch';
    const switched = await pushContext.newPage();
    await go(switched, '/sign-in');
    await signIn(switched, '0002');
    await observer.waitForFunction(async () => (await (await navigator.serviceWorker.ready).getNotifications()).length === 0);
    // Signing in to another account on the same installation revokes the old binding.
    assert.equal(await recordedBinding(), undefined);
    await go(switched, '/inbox?notification=' + opaqueId);
    await text(switched, 'This notification is unavailable for your current account.');
    await pushContext.close();

    stage = 'direct notification authorization and delivery';
    const post = (json, bearer = token, status = 201) => api('/staff/messages', { token: bearer, json, status });
    const oldClient = { token: worker.accessToken };
    const draft = { warehouseId: warehouse, recipientId: worker.user.id, clientOperationId: randomUUID(),
      subject: 'Synthetic warehouse update', message: 'Please check the arriving cartons.' };
    const [firstSend, duplicate] = await Promise.all([post(draft), post(draft)]);
    assert.equal(duplicate.id, firstSend.id);
    await post({ ...draft, subject: 'Changed' }, token, 409);
    await post({ ...draft, clientOperationId: randomUUID() }, worker.accessToken, 403);
    await post({ ...draft, recipientId: owner.user.id, clientOperationId: randomUUID() }, trader.accessToken, 403);
    await post({ ...draft, warehouseId: second, clientOperationId: randomUUID() }, trader.accessToken, 403);
    const otherTenant = await api('/auth/login', { status: 201, json: { phone: '0004', password } });
    await post({ ...draft, clientOperationId: randomUUID() }, otherTenant.accessToken, 403);
    await post({ ...draft, message: ' ', clientOperationId: randomUUID() }, token, 400);
    const staffRecipients = (await api('/staff/message-recipients?warehouseId=' + warehouse, { token: trader.accessToken })).items;
    assert.ok(staffRecipients.some(item => item.id === worker.user.id));
    assert.ok(staffRecipients.every(item => item.role === 'worker'));
    const fromTrader = await post({ ...draft, clientOperationId: randomUUID() }, trader.accessToken);
    await api('/staff/inbox/' + firstSend.id, { ...oldClient, status: 404 });
    assert.ok(!(await api('/staff/inbox', oldClient)).items.some(item => item.id === firstSend.id));
    const readPath = '/staff/inbox/' + firstSend.id;
    const received = await api(readPath + '?includeMessages=1', oldClient);
    assert.equal(received.message, draft.message);
    assert.equal(received.reviewId, null);
    await api(readPath + '?includeMessages=1', { token: trader.accessToken, status: 404 });
    await api(readPath, { method: 'DELETE', token: worker.accessToken, status: 403 });
    const read = () => api(readPath + '/open?includeMessages=1', { ...oldClient, method: 'PATCH' });
    assert.equal((await read()).openedAt, (await read()).openedAt);
    const workerUnread = await api('/staff/inbox?includeMessages=1&unread=1', oldClient);
    assert.ok(workerUnread.items.some(item => item.id === fromTrader.id));
    assert.ok(!workerUnread.items.some(item => item.id === firstSend.id));
    const sent = (await api('/staff/inbox/sent', { token })).items;
    assert.deepEqual(sent.map(item => item.id), [firstSend.id]);
    assert.equal((await pool.query("SELECT count(*)::int AS count FROM audit_events WHERE entity_id=$1 AND action='staff.notification.sent' AND before IS NULL AND after IS NULL", [firstSend.id])).rows[0].count, 1);

    stage = 'Office compose, live read, and owner-only delete';
    const { page: compose } = await makePage();
    await go(compose, '/sign-in');
    await signIn(compose, '0001');
    await go(compose, '/inbox');
    await checkComposeLayout(compose, 'Send notification');
    const composeWarehousePicker = composePickers + '[aria-label="Warehouse"]';
    const recipientPicker = '[role=combobox][aria-label="Recipient"]';
    await text(compose, 'Yiwu Warehouse', composeWarehousePicker);
    const selectTrader = async () => {
      await compose.waitForSelector(recipientPicker + ':enabled');
      await compose.click(recipientPicker);
      await click(compose, trader.user.name + ' · Trader', '[role=option]');
    };
    await selectTrader();
    await capture(compose, 'notification-compose-desktop');
    await compose.click(composeWarehousePicker);
    await click(compose, 'Ningbo Warehouse', '[role=option]');
    await text(compose, 'Select a recipient', recipientPicker);
    assert.equal(await compose.$eval('[role=dialog] button[type=submit]', button => button.disabled), true);
    await compose.click(composeWarehousePicker);
    await click(compose, 'Yiwu Warehouse', '[role=option]');
    await selectTrader();
    await compose.type('[name=subject]', 'Check today’s arrival');
    await compose.type('[name=message]', 'Confirm the expected time for the Yiwu delivery.');
    await click(compose, 'Send notification', '[role=dialog] button');
    await text(compose, 'Notification sent.', 'main [role=status]');
    await text(compose, 'Check today’s arrival');
    await text(page, 'Check today’s arrival');
    await page.click('main a[href^="/inbox?notification="]');
    await text(page, 'Confirm the expected time for the Yiwu delivery.', '[role=dialog]');
    await click(page, 'Close', '[role=dialog] button');
    assert.equal(await page.$('button[id^="staff-actions-"]'), null);
    stage = 'bell bulk read';
    const secondDraft = { ...draft, recipientId: trader.user.id, clientOperationId: randomUUID(), subject: 'Synthetic bell read' };
    await post(secondDraft);
    await page.waitForSelector('header button[data-notification-bell][aria-label="Notifications, 1 unread"]');
    await page.click('header button[data-notification-bell]');
    await click(page, 'Mark all as read', '[role=dialog] button:has(svg)');
    await page.waitForSelector('header button[data-notification-bell][aria-label="Notifications"]');
    await page.keyboard.press('Escape');
    stage = 'owner-only delete and inbox bulk read';
    await click(compose, 'All', 'main button');
    await compose.waitForSelector('#staff-actions-' + older.rows[0].id);
    await compose.click('#staff-actions-' + older.rows[0].id);
    await click(compose, 'Delete notification', '[role=menuitem]');
    await click(compose, 'Delete notification', '[role=dialog] button');
    await compose.waitForSelector('#staff-actions-' + older.rows[0].id, { hidden: true });
    await api('/staff/inbox/' + older.rows[0].id, { token, status: 404 });
    await api(seeded.review, { token });
    await click(compose, 'Mark all as read', 'main button');
    await compose.waitForFunction(() => [...document.querySelectorAll('main button')].some(button => button.textContent === 'Mark all as read' && button.disabled));
    await compose.waitForFunction(() => document.querySelector('aside nav a[href="/inbox"]')?.getAttribute('aria-label') === null);
    console.log('PASS Office header: warehouse switching, persisted language selection, visible menus, profile links and keyboard focus on desktop and at 320 px in EN/AR/ZH.');
    console.log('PASS Office navigation: owner-only Trash, Notifications route and unread badge, pinned Settings and sign-out on mobile EN/AR/ZH, mobile drawer navigation and desktop keyboard sign-out.');
    console.log('PASS notification layouts: bell footer and both bulk read controls, aligned compose pickers and icons, warehouse switching, send feedback and Escape focus at desktop and 320 px EN/AR/ZH.');
    console.log('PASS direct notifications: role and warehouse scope, replay, legacy clients, sent history, live read, owner dismissal and read-all.');
    console.log('PASS simulated Web Push: binding uses login installation UUID, expiry rotates endpoint, closed Office page receives a generic Chromium-injected alert, and account switch clears it.');
    console.log('PASS staff inbox Chrome: permissions, paging, live and reconnect, duplicates, issue and warehouse links, independent views and opens, denied push, stale alert, switching accounts, and narrow EN/AR/ZH.');
  } catch (error) {
    await capture(page, 'staff-inbox-failure');
    throw new Error(stage + ': ' + error.message, {cause:error});
  } finally {
    for (const socket of sockets) socket.destroy();
    await Promise.race([browser.close(), delay(4000, {ref:false})]);
    browser.process()?.kill();
    gateway.closeAllConnections();
    gateway.close();
  }
}
module.exports = { checkStaffInboxBrowser };
