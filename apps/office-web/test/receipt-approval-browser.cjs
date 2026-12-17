const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { readFile } = require('node:fs/promises');
const { join } = require('node:path');
const { approvalDetails } = require('../../server/test/receipt-approval-fixture.cjs');

const modal = '[role="dialog"]';
const approvalButton = 'main button[type="submit"]';

async function field(page, label, value, scope = 'main') {
  const match = await page.waitForFunction((label, scope) => Array.from(document.querySelectorAll(scope + ' label'))
    .find(node => node.textContent.trim().startsWith(label) && node.htmlFor)?.control, {}, label, scope);
  const input = match.asElement();
  if (value === undefined) return input.evaluate(node => node.value);
  await input.click({ clickCount: 3 });
  await page.keyboard.press('Backspace');
  await input.type(value);
}

function route(posting) {
  return '/receiving/reviews/' + posting.receipt.reviewId + '?' + new URLSearchParams({
    warehouseId: posting.warehouseId, tab: 'approval',
  });
}

async function checkReceiptApprovalBrowser(api, fixture, accounts, browser, pool) {
  const { warehouse, unassigned: second, supplier, customer, product } = fixture;
  const { owner, trader, worker } = accounts;
  const { pageFor, path, present, click, capture, requests } = browser;
  const page = await pageFor(owner);
  const traderPage = await pageFor(trader);
  const token = owner.accessToken;
  const workerToken = worker.accessToken;
  let stage = 'creating a priced partial delivery';

  async function receive(warehouseId, brand, expected, observed) {
    const order = await api('/orders', { token, status: 201, json: {
      warehouseId, supplierId: supplier, customerId: customer,
      lines: [{ productId: product, brand, ...expected }],
    } });
    await api('/orders/' + order.id + '/confirm', { token, method: 'POST' });
    const receipt = await api('/receipts/confirm', { token: workerToken, json: {
      warehouseId, orderId: order.id, clientOperationId: randomUUID(),
      lines: [{ orderLineId: order.lines[0].id, ...observed }],
    } });
    return { order, receipt, warehouseId, apiPath: '/warehouses/' + warehouseId + '/receipt-reviews/' + receipt.reviewId };
  }
  const current = posting => api(posting.apiPath, { token });
  const change = (posting, action, expectedRevision, fields = {}, options = {}) => api(posting.apiPath + '/' + action, {
    token, ...options, json: { expectedRevision, clientOperationId: randomUUID(), ...fields },
  });
  const receiptUrl = posting => '/receipts/' + posting.receipt.id;

  async function fillContact(activePage) {
    await field(activePage, 'Customer name', 'Synthetic Home Co.');
    await field(activePage, 'WhatsApp number', '+12025550143');
    await field(activePage, 'Sender', 'Synthetic Supplier');
    await field(activePage, 'Recipient', 'Synthetic Receiving Desk');
    await field(activePage, 'Receiving area', 'Ningbo receiving');
    await field(activePage, 'Shipping mark', 'SYNTHETIC-APPROVAL');
    await field(activePage, 'Customer-facing notes', 'Use the receiving entrance.');
  }
  async function choose(activePage, value, scope = 'main') {
    await click(activePage, value, scope + ' fieldset label');
  }

  try {
    const priced = await receive(second, 'OFFICE-BROWSER-PRICE', { cartons: 18, qtyPerCarton: 40 },
      { cartons: 16, unitsPerCarton: 25, lengthCm: 50, widthCm: 40, heightCm: 30, weightKg: 32,
        condition: 'damaged', observation: 'PRIVATE-APPROVAL-OBSERVATION' });
    let review = await current(priced);
    const packing = review.issues.find(issue => issue.kind === 'packing');
    const damage = review.issues.find(issue => issue.kind === 'damaged');
    assert.ok(packing && damage);
    const expectedPrice = approvalDetails({ pricing: { decision: 'priced', currency: 'USD', ratePerCbm: '19.9900' } });
    await change(priced, 'approve', review.revision, { approval: expectedPrice }, { status: 409 });
    await change(priced, 'approve', review.revision, { approval: expectedPrice }, { token: trader.accessToken, status: 403 });
    await change(priced, 'approve', review.revision, { approval: expectedPrice }, { token: workerToken, status: 403 });
    const consentPath = priced.apiPath + '/whatsapp-consent';
    const lookup = (number = '+12025550143', access = token, status = 200) => api(consentPath + '/lookup', { token: access, status, json: { number } });
    await lookup('+12025550143', workerToken, 403);
    await lookup('2025550143', token, 400);
    await lookup('+12025550143', trader.accessToken, [403, 404]);
    assert.equal((await lookup()).consent, 'consent_missing');
    const initialConsent = await pool.query('SELECT 1 FROM receipt_whatsapp_consent WHERE review_id=$1', [priced.receipt.reviewId]);
    assert.equal(initialConsent.rowCount, 0);

    stage = 'warehouse denial, unresolved issues and missing evidence';
    await path(traderPage, route(priced));
    await present(traderPage, 'This receipt is unavailable', '.record-state');
    assert.equal(await traderPage.$(approvalButton), null);
    await path(page, route(priced));
    await present(page, 'Ningbo Warehouse');
    await present(page, 'Packing discrepancy');
    assert.equal(await page.$eval(approvalButton, button => button.disabled), true);
    let result = await change(priced, 'return', review.revision, { issueId: damage.id, note: 'Attach a damage photo.', requiredEvidence: ['damage_photo'] });
    result = await change(priced, 'reply', result.revision, { issueId: damage.id, note: 'Damage confirmed.' }, { token: workerToken });
    for (const issue of (await current(priced)).issues) {
      result = await change(priced, 'resolve', result.revision, { issueId: issue.id, note: 'PRIVATE-APPROVAL-RESOLUTION' });
    }
    const missing = await change(priced, 'approve', result.revision, { approval: expectedPrice }, { status: 409 });
    assert.equal(missing.code, 'REQUIRED_RECEIPT_EVIDENCE');
    await path(page, route(priced));
    await present(page, 'Missing Damage photo');
    assert.equal(await page.$eval(approvalButton, button => button.disabled), true);
    await capture(page, 'approval-blocked');

    const file = new FormData();
    file.set('uploadId', randomUUID());
    file.set('entityType', 'receipt');
    file.set('entityId', priced.receipt.id);
    file.set('purpose', 'damage_photo');
    const png = await readFile(join(__dirname, '../../server/dist/assets/receipt-documents/voucher-logo.png'));
    file.set('file', new Blob([png], { type: 'image/png' }), 'PRIVATE-DAMAGE.png');
    await api('/files?warehouseId=' + second, { token: workerToken, status: 201, form: file });

    stage = 'priced preview and recorded consent';
    await path(page, route(priced));
    await present(page, 'Requested evidence present');
    await fillContact(page);
    await choose(page, 'Priced');
    await page.select('main select', 'USD');
    await field(page, 'Rate per CBM', '19.9900');
    await present(page, 'USD 19.19');
    await present(page, 'Missing consent');
    await click(page, 'Record opt-in or withdrawal');
    await choose(page, 'Opted in', modal);
    await field(page, 'Consent record reference', 'SYNTHETIC-OPT-IN', modal);
    await click(page, 'Save consent', modal + ' button');
    await page.waitForSelector(modal, { hidden: true });
    await present(page, 'Opted in');
    assert.equal((await lookup()).consent, 'opted_in');
    assert.equal((await lookup('+12025550144')).consent, 'consent_missing');
    await click(page, 'Record opt-in or withdrawal');
    await choose(page, 'Withdrawn', modal);
    await field(page, 'Consent record reference', 'SYNTHETIC-WITHDRAWAL', modal);
    await click(page, 'Save consent', modal + ' button');
    await present(page, 'Withdrawn');
    assert.equal((await lookup()).consent, 'consent_withdrawn');
    assert.equal((await current(priced)).stockState, 'held');
    await click(page, 'Preview voucher');
    await present(page, 'GOODS RECEIPT VOUCHER');
    await present(page, 'Use the receiving entrance.');
    await present(page, 'Estimated');
    assert.doesNotMatch(await page.$eval('main', node => node.textContent), /PRIVATE-APPROVAL|PRIVATE-DAMAGE/);
    await capture(page, 'approval-voucher-priced');
    await click(page, 'Back to approval');
    assert.equal(await page.evaluate(() => document.activeElement.textContent.trim()), 'Preview voucher');

    stage = 'stale revision preserves draft and exact retry releases once';
    review = await current(priced);
    requests.before = { path: priced.apiPath + '/approve', run: () => change(priced, 'reassign', review.revision, { assigneeId: owner.user.id }) };
    await click(page, 'Approve and release', approvalButton);
    await present(page, 'This review changed while you were writing.');
    assert.equal(await field(page, 'Customer-facing notes'), 'Use the receiving entrance.');
    await click(page, 'Reload latest revision');
    await page.waitForFunction(() => !document.querySelector('main [role="alert"]'));
    assert.equal(await field(page, 'Rate per CBM'), '19.9900');
    await field(page, 'Customer-facing notes', 'Use the second receiving entrance.');
    requests.dropNext = priced.apiPath + '/approve';
    await click(page, 'Approve and release', approvalButton);
    await present(page, 'The approval response was lost.');
    assert.equal((await current(priced)).stockState, 'released');
    await click(page, 'Retry same approval', approvalButton);
    await present(page, 'Receipt approved and stock released');
    await present(page, '320 pieces still open');
    await present(page, 'USD 19.19');
    await present(page, 'On hold');
    await capture(page, 'approval-success');
    const writes = requests.commands.filter(entry => entry.path === priced.apiPath + '/approve');
    assert.equal(writes.length, 3);
    assert.notEqual(writes[0].body.clientOperationId, writes[1].body.clientOperationId);
    assert.deepEqual(writes[1].body, writes[2].body);
    assert.ok(writes[1].body.expectedRevision > writes[0].body.expectedRevision);
    const [release, order, snapshot] = await Promise.all([
      api(receiptUrl(priced), { token }), api('/orders/' + priced.order.id, { token }), api(priced.apiPath + '/approval', { token }),
    ]);
    assert.deepEqual(release.stockMovements.map(move => [move.cartons, move.qty]), [[16, 400]]);
    assert.equal(order.status, 'partly_received');
    assert.equal(order.lines[0].remainingUnits, 320);
    assert.equal(snapshot.pricing.totalCost, '19.19');
    await lookup('+12025550144', token, 409);
    assert.equal(snapshot.customerNotes, 'Use the second receiving entrance.');
    const { rows: [saved] } = await pool.query(`SELECT
      (SELECT count(*)::integer FROM receipt_approvals WHERE receipt_id=$1) snapshots,
      (SELECT count(*)::integer FROM export_jobs WHERE approval_receipt_id=$1 AND kind='receipt_voucher') vouchers,
      (SELECT count(*)::integer FROM receipt_whatsapp_deliveries WHERE receipt_id=$1) intents`, [priced.receipt.id]);
    assert.deepEqual(saved, { snapshots: 1, vouchers: 1, intents: 1 });

    stage = 'assigned trader, unknown CBM and unpriced delivery';
    const unpriced = await receive(warehouse, 'OFFICE-BROWSER-NO-PRICE', { cartons: 3, qtyPerCarton: 4 },
      { cartons: 3, unitsPerCarton: 4 });
    await path(traderPage, route(unpriced));
    await present(traderPage, 'An authorized owner or the assigned trader');
    assert.equal(await traderPage.$(approvalButton), null);
    review = await current(unpriced);
    await change(unpriced, 'approve', review.revision, { approval: expectedPrice }, { token: trader.accessToken, status: 403 });
    const assigned = await change(unpriced, 'reassign', review.revision, { assigneeId: trader.user.id });
    const missingCbm = await change(unpriced, 'approve', assigned.revision, { approval: expectedPrice }, { token: trader.accessToken, status: 409 });
    assert.equal(missingCbm.code, 'APPROVAL_CBM_REQUIRED');
    for (const [language, title, direction] of [
      ['en', 'Customer and voucher details', 'ltr'],
      ['ar', 'بيانات العميل والسند', 'rtl'], ['zh-Hans', '客户和凭证信息', 'ltr'],
    ]) {
      const localized = await pageFor(trader, language, true);
      await path(localized, route(unpriced));
      await present(localized, title);
      assert.deepEqual(await localized.evaluate(() => [document.documentElement.dir,
        document.documentElement.scrollWidth <= window.innerWidth]), [direction, true]);
      await capture(localized, 'approval-' + language);
    }
    await path(traderPage, route(unpriced));
    await fillContact(traderPage);
    await choose(traderPage, 'Priced');
    await present(traderPage, 'Pricing requires a recorded volume');
    assert.equal(await traderPage.$eval(approvalButton, button => button.disabled), true);
    await choose(traderPage, 'Unpriced');
    await click(traderPage, 'Preview voucher');
    await present(traderPage, 'CBM Cost');
    const line = await traderPage.$$eval('[lang="en"][dir="ltr"] strong', nodes =>
      nodes.filter(node => ['CBM Cost', 'Total Cost'].includes(node.textContent)).map(node => node.parentElement.textContent.trim()));
    assert.deepEqual(line, ['CBM Cost', 'Total Cost']);
    await click(traderPage, 'Back to approval');
    await traderPage.focus(approvalButton);
    await traderPage.keyboard.press('Enter');
    await present(traderPage, 'Receipt approved and stock released');
    const unpricedSnapshot = await api(unpriced.apiPath + '/approval', { token });
    assert.deepEqual(unpricedSnapshot.pricing, { decision: 'unpriced', ratePerCbm: null, currency: null, totalCost: null });

    stage = 'historically posted receipt cannot release again';
    await pool.query('UPDATE warehouses SET receipt_review_enabled=false WHERE id=$1', [second]);
    const legacy = await receive(second, 'OFFICE-BROWSER-POSTED', { cartons: 2, qtyPerCarton: 4 }, { cartons: 2 });
    const existing = await api(receiptUrl(legacy), { token });
    const created = await api('/warehouses/' + second + '/receipt-reviews', { token, json: {
      receiptId: legacy.receipt.id, expectedRevision: 0, clientOperationId: randomUUID(),
    } });
    legacy.receipt.reviewId = created.id;
    legacy.apiPath = '/warehouses/' + second + '/receipt-reviews/' + created.id;
    await path(page, route(legacy));
    await present(page, 'This receipt has already been posted to stock.');
    assert.equal(await page.$(approvalButton), null);
    await change(legacy, 'approve', created.revision, { approval: expectedPrice }, { status: 409 });
    await change(legacy, 'approve', created.revision);
    const legacyAfter = await api(receiptUrl(legacy), { token });
    assert.deepEqual(legacyAfter.stockMovements, existing.stockMovements);
    await api(legacy.apiPath + '/approval', { token, status: 404 });
    console.log('PASS receipt-approval browser: warehouse and role denials, issues and evidence, priced and unpriced snapshots, CBM validation, consent and private preview, stale draft, exact operation replay, partial stock, historical receipt, keyboard and narrow EN/AR/ZH.');
  } catch (error) {
    await capture(page, 'approval-failure');
    throw new Error(stage + ': ' + error.message, { cause: error });
  }
}

module.exports = { checkReceiptApprovalBrowser };
