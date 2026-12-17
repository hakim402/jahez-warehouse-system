const assert = require('node:assert/strict');
const { test } = require('node:test');
const { WhatsAppProvider } = require('../dist/modules/customer-whatsapp/whatsapp-provider');

test('simulated Meta media and template requests classify provider outcomes', async t => {
  const env = {
    WHATSAPP_ENABLED: 'true', WHATSAPP_GRAPH_VERSION: 'v27.0', WHATSAPP_PHONE_NUMBER_ID: '123456',
    WHATSAPP_BUSINESS_ACCOUNT_ID: '123999', WHATSAPP_ACCESS_TOKEN: 'synthetic-token',
    WHATSAPP_TEMPLATE_NAME: 'goods_receipt_ar', WHATSAPP_TEMPLATE_LANGUAGE: 'ar',
    WHATSAPP_APP_SECRET: 'synthetic-secret', WHATSAPP_VERIFY_TOKEN: 'synthetic-verify',
  };
  const previous = Object.fromEntries(Object.keys(env).map(key => [key, process.env[key]]));
  Object.assign(process.env, env);
  t.after(() => {
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
  });
  const provider = new WhatsAppProvider();
  const base = 'https://graph.facebook.com/v27.0/123456';
  const input = {
    number: '+12025550171', reference: 'R-SYNTHETIC', attemptId: '21c80184-24c9-45fc-af0c-e5f9683a1761',
    mediaId: '456789', fileName: 'goods-receipt-R-SYNTHETIC.pdf',
  };
  const pdf = Buffer.from('%PDF-1.7\nsynthetic');
  const responses = [
    Response.json({ id: input.mediaId }),
    Response.json({ messages: [{ id: 'wamid.simulated' }] }),
    Response.json({ error: { code: 130429 } }, { status: 429, headers: { 'Retry-After': '75' } }),
    Response.json({ error: { code: 130429 } }, { status: 503 }),
    Response.json({ error: { code: 132001 } }, { status: 400 }),
    new Error('simulated response timeout'),
    Response.json({}),
  ];
  const fetchMock = t.mock.method(globalThis, 'fetch', async (url, request) => {
    assert.equal(request.headers.Authorization, 'Bearer synthetic-token');
    assert.equal(request.redirect, 'error');
    assert.equal(request.method, 'POST');
    if (request.body instanceof FormData) {
      assert.equal(url, base + '/media');
      assert.equal(request.body.get('type'), 'application/pdf');
      assert.equal(request.body.get('messaging_product'), 'whatsapp');
      assert.equal(request.body.get('file').name, input.fileName);
      assert.deepEqual(Buffer.from(await request.body.get('file').arrayBuffer()), pdf);
    } else {
      assert.equal(url, base + '/messages');
      assert.deepEqual(JSON.parse(request.body), {
        messaging_product: 'whatsapp', recipient_type: 'individual', to: '12025550171', type: 'template',
        biz_opaque_callback_data: input.attemptId,
        template: { name: 'goods_receipt_ar', language: { code: 'ar' }, components: [
          { type: 'header', parameters: [{ type: 'document', document: { id: input.mediaId, filename: input.fileName } }] },
          { type: 'body', parameters: [{ type: 'text', text: input.reference }] },
        ] },
      });
    }
    const response = responses.shift();
    if (response instanceof Error) throw response;
    return response;
  });
  assert.deepEqual(await provider.upload(pdf, input.fileName), { mediaId: input.mediaId });
  assert.deepEqual(await provider.send(input), { status: 'accepted', messageId: 'wamid.simulated' });
  assert.deepEqual(await provider.send(input), { status: 'retry', code: 130429, delay: 75 });
  assert.equal((await provider.send(input)).status, 'uncertain');
  assert.deepEqual(await provider.send(input), { status: 'failed', code: 132001 });
  assert.equal((await provider.send(input)).status, 'uncertain');
  assert.equal((await provider.send(input)).status, 'uncertain');
  process.env.WHATSAPP_ENABLED = 'false';
  assert.equal(provider.sender(), null);
  assert.equal((await provider.send(input)).status, 'failed');
  assert.equal(fetchMock.mock.callCount(), 7);
});
