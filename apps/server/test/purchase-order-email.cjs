const assert = require('node:assert/strict');
const { renderPurchaseOrderEmail } = require('../dist/modules/document-email/purchase-order-email');
const { DocumentEmailProvider } = require('../dist/modules/document-email/document-email.provider');

(async () => {
  const filename = 'purchase-order-<test>&".pdf';
  const template = await renderPurchaseOrderEmail(filename);
  assert.ok(template.html.includes('purchase-order-&lt;test&gt;&amp;&quot;.pdf'));
  assert.ok(!template.html.includes(filename), 'Filename must not become HTML');
  assert.ok(template.html.includes('dir="rtl"') && template.text.includes('أمر الشراء'));
  assert.equal(template.inlineImages[0].cid, 'purchase-order-mark@jahez.online');
  assert.equal(template.inlineImages[0].content.subarray(1, 4).toString(), 'PNG');
  assert.ok(!template.html.includes('https://'), 'Email must not expose a private document URL or load a remote image');
  const expense = await renderPurchaseOrderEmail('expense-<test>.pdf', true);
  assert.ok(expense.html.includes('EXPENSE STATEMENT') && expense.html.includes('بيان المصروف'));
  assert.ok(expense.html.includes('expense-&lt;test&gt;.pdf'));
  assert.ok(!expense.html.includes('PURCHASE ORDER'));
  assert.ok(expense.text.includes('expense statement'));
  Object.assign(process.env, { DOCUMENT_EMAIL_PROVIDER: 'resend', DOCUMENT_EMAIL_ENABLED: 'true',
    ACCOUNT_EMAIL_RESEND_KEY: 'synthetic', ACCOUNT_EMAIL_FROM: 'Jahez <info@example.test>', DOCUMENT_EMAIL_WEBHOOK_SECRET: 'synthetic' });
  let payload;
  const originalFetch = global.fetch;
  global.fetch = async (url, options) => {
    assert.equal(url, 'https://api.resend.com/emails');
    assert.equal(options.headers['Idempotency-Key'], 'jahez-document/synthetic-key');
    payload = JSON.parse(options.body);
    return new Response(JSON.stringify({ id: '00000000-0000-4000-8000-000000000001' }), { status: 200 });
  };
  try {
    const bytes = Buffer.from('%PDF-synthetic');
    const result = await new DocumentEmailProvider().send('customer@example.test', 'purchase_order_pdf', filename, bytes, 'synthetic-key');
    assert.equal(result.status, 'accepted');
    assert.equal(payload.html, template.html);
    assert.equal(payload.text, template.text);
    assert.deepEqual(Buffer.from(payload.attachments[0].content, 'base64'), bytes);
    assert.equal(payload.attachments[1].content_id, template.inlineImages[0].cid);
    assert.deepEqual(Buffer.from(payload.attachments[1].content, 'base64'), template.inlineImages[0].content);
    const expenseResult = await new DocumentEmailProvider().send('customer@example.test', 'expense_pdf', 'expense-test.pdf', bytes, 'synthetic-key');
    assert.equal(expenseResult.status, 'accepted');
    assert.ok(payload.html.includes('EXPENSE STATEMENT'));
    assert.deepEqual(Buffer.from(payload.attachments[0].content, 'base64'), bytes);
  } finally { global.fetch = originalFetch; }
  console.log('PASS purchase-order email: escaped dynamic content, bilingual HTML/text, embedded brand mark, exact PDF and Resend payload/idempotency.');
})().catch(error => { console.error(error); process.exitCode = 1; });
