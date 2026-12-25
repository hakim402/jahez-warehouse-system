const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');

async function checkUnexpectedProductsBrowser(api, fixture, accounts, browser) {
  const { warehouse, supplier, customer, product } = fixture;
  const { owner, worker } = accounts;
  const { page, pageFor, path, present, click, capture, requests } = browser;
  const token = owner.accessToken;
  const order = await api('/orders', { token, status: 201, json: { warehouseId: warehouse, supplierId: supplier,
    customerId: customer, lines: [{ productId: product, cartons: 10, qtyPerCarton: 40 }] } });
  await api('/orders/' + order.id + '/confirm', { token, method: 'POST' });
  const receipt = await api('/receipts/confirm', { token: worker.accessToken, json: {
    clientOperationId: randomUUID(), warehouseId: warehouse, orderId: order.id,
    lines: [{ orderLineId: order.lines[0].id, cartons: 8, unitsPerCarton: 40 },
      { receiptLineId: randomUUID(), unexpectedKind: 'wrong', observedName: 'Observed chargers',
        orderLineId: order.lines[0].id, cartons: 2, unitsPerCarton: 40 }],
  } });
  const reviewPath = '/warehouses/' + warehouse + '/receipt-reviews/' + receipt.reviewId;
  const route = tab => '/review-queue/' + receipt.reviewId + '?warehouseId=' + warehouse + '&tab=' + tab;
  await path(page, route('comparison'));
  await present(page, 'Unexpected products');
  await present(page, '320');
  await present(page, '80');
  await capture(page, 'unexpected-comparison-desktop', true);
  await click(page, 'Resolve product identity');
  await present(page, 'Match existing catalog product', '[role="dialog"]');
  await click(page, 'Save product resolution', '[role="dialog"] button');
  await present(page, 'Enter a note', '[role="dialog"]');
  const field = async (label, value) => {
    const handle = await page.waitForFunction(label => [...document.querySelectorAll('[role="dialog"] label')]
      .find(node => node.textContent.trim().startsWith(label) && node.htmlFor)?.control, {}, label);
    const input = handle.asElement();
    await input.click({ clickCount: 3 });
    await page.keyboard.press('Backspace');
    await input.type(value);
    await handle.dispose();
  };
  await field('Resolution note', 'Keep unidentified goods on hold');
  await click(page, 'Save product resolution', '[role="dialog"] button');
  await page.waitForFunction(() => !document.querySelector('[role="dialog"]'));
  assert.equal((await api(reviewPath, { token })).stockState, 'held');
  await path(page, route('comparison'));
  await present(page, 'Unexpected products');
  await click(page, 'Resolve product identity');
  await click(page, 'Create verified catalog product', '[role="dialog"] label');
  await field('SKU', 'BROWSER-CHARGERS');
  await field('Resolution note', 'Verified chargers accepted separately');
  await click(page, 'Accept as separate received stock', '[role="dialog"] label');
  requests.dropNext = reviewPath + '/identify';
  await click(page, 'Save product resolution', '[role="dialog"] button');
  await present(page, 'The response was not confirmed', '[role="dialog"]');
  assert.equal(await page.$eval('[role="dialog"] button[aria-label="Close"]', button => button.disabled), true);
  await page.keyboard.press('Escape');
  assert.ok(await page.$('[role="dialog"]'));
  await click(page, 'Try again', '[role="dialog"] button');
  await page.waitForFunction(() => !document.querySelector('[role="dialog"]'));
  const commands = requests.commands.filter(command => command.path === reviewPath + '/identify');
  assert.deepEqual(commands.at(-1).body, commands.at(-2).body);
  const catalog = await api('/products', { token });
  assert.equal(catalog.filter(item => item.sku === 'BROWSER-CHARGERS').length, 1);
  const review = await api(reviewPath, { token });
  assert.equal(review.stockState, 'held');
  assert.equal(review.actualRevisions.at(-1).lines.find(line => line.unexpectedKind).disposition, 'accepted');
  await path(page, route('approval'));
  await present(page, 'Separate stock');
  await present(page, 'Purchase order fulfillment');
  assert.equal(await page.$eval('main button[type="submit"]', button => button.disabled), true);
  await capture(page, 'unexpected-approval-blocked', true);
  for (const [locale, title, balance] of [['en', 'Unexpected products', 'Purchase order fulfillment'],
    ['ar', 'منتجات غير متوقعة', 'الوفاء بطلب الشراء'], ['zh-Hans', '非预期产品', '采购单履行情况']]) {
    const narrow = await pageFor(owner, locale, true);
    try {
      await path(narrow, route('comparison'));
      await present(narrow, title);
      assert.equal(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
      assert.equal(await narrow.$eval('html', node => node.dir), locale === 'ar' ? 'rtl' : 'ltr');
      await capture(narrow, 'unexpected-' + locale + '-narrow', true);
      await path(narrow, route('approval'));
      await present(narrow, balance);
      assert.equal(await narrow.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
      await capture(narrow, 'unexpected-approval-' + locale + '-narrow', true);
    } finally { await narrow.browserContext().close(); }
  }
  await path(page, route('history'));
  await present(page, 'Product identity / disposition recorded');
  await path(page, route('evidence'));
  await present(page, 'Evidence');
  console.log('PASS unexpected Office browser: validation, hold, create/accept, lost-response exact retry, no duplicate catalog entry, blocked approval, EN/AR/Chinese desktop/narrow layouts, history/evidence.');
}
module.exports = { checkUnexpectedProductsBrowser };
