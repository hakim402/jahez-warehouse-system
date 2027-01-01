const test = require('node:test');
const assert = require('node:assert/strict');
const { generateKeyPairSync, randomUUID } = require('node:crypto');
const { EventEmitter } = require('node:events');
const http2 = require('node:http2');
const webPush = require('web-push');

test('staff push adapters serialize generic alerts and classify provider responses', async t => {
  const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  Object.assign(process.env, {
    STAFF_APNS_KEY_ID: 'test-key',
    STAFF_APNS_TEAM_ID: 'test-team',
    STAFF_APNS_PRIVATE_KEY: privateKey.export({ type: 'pkcs8', format: 'pem' }).replaceAll('\n', '\\n'),
    STAFF_APNS_TOPIC: 'online.jahez.test',
    STAFF_APNS_SANDBOX: 'true',
    STAFF_XIAOMI_APP_SECRET: 'test-secret',
    STAFF_XIAOMI_PACKAGE: 'online.jahez.test',
    STAFF_XIAOMI_CHANNEL_ID: 'test-channel',
    STAFF_XIAOMI_TEMPLATE_ID: 'test-template',
    STAFF_WEB_PUSH_SUBJECT: 'mailto:example@example.com',
    STAFF_WEB_PUSH_PUBLIC_KEY: 'test-public',
    STAFF_WEB_PUSH_PRIVATE_KEY: 'test-private',
  });
  const id = randomUUID();
  const alert = { title: 'Jahez', body: 'You have a warehouse update.' };
  let apnsStatus = 200;
  let expectedSound = true;
  let expectedChannel = 'test-channel';
  t.mock.method(http2, 'connect', authority => {
    assert.equal(authority, 'https://api.sandbox.push.apple.com');
    const client = new EventEmitter();
    client.destroy = () => {};
    client.request = headers => {
      assert.equal(headers['apns-push-type'], 'alert');
      assert.equal(headers['apns-collapse-id'], id);
      assert.equal(headers['apns-topic'], 'online.jahez.test');
      assert.match(headers.authorization, /^bearer [\w.-]+$/);
      const stream = new EventEmitter();
      stream.setEncoding = stream.setTimeout = () => {};
      stream.end = body => {
        assert.deepEqual(JSON.parse(body), { aps: { alert, ...(expectedSound ? { sound: 'default' } : {}) }, notificationId: id });
        stream.emit('response', { ':status': apnsStatus });
        stream.emit('end');
      };
      return stream;
    };
    return client;
  });
  let xiaomiCode = 0;
  t.mock.method(global, 'fetch', async (url, args) => {
    assert.equal(url, 'https://api.xmpush.xiaomi.com/v3/message/regid');
    assert.equal(args.redirect, 'error');
    assert.equal(args.body.get('extra.template_id'), 'test-template');
    assert.equal(args.body.get('extra.channel_id'), expectedChannel);
    assert.equal(args.body.get('extra.jobkey'), id);
    assert.equal(args.body.get('extra.notify_foreground'), '0');
    assert.equal(args.body.get('notify_type'), expectedChannel.endsWith('_silent') ? '0' : '1');
    assert.match(args.body.get('notify_id'), /^\d+$/);
    assert.match(args.body.get('extra.intent_uri'), new RegExp('S.notificationId=' + id));
    assert.deepEqual(JSON.parse(args.body.get('payload')), { notificationId: id });
    return { ok: true, status: 200, json: async () => ({ code: xiaomiCode }) };
  });
  let webStatus = 201;
  const target = { endpoint: 'https://fcm.googleapis.com/fcm/send/test', keys: { p256dh: 'test', auth: 'test' } };
  const browser = t.mock.method(webPush, 'sendNotification', async (subscription, body, options) => {
    assert.deepEqual(subscription, target);
    assert.deepEqual(JSON.parse(body), { ...alert, notificationId: id });
    assert.equal(options.TTL, 86400);
    if (webStatus !== 201) throw { statusCode: webStatus };
  });

  const { StaffPushProviders } = require('../dist/modules/staff-notifications/staff-push.providers');
  const providers = new StaffPushProviders();
  const mobile = { token: 'synthetic-provider-token' };
  assert.equal(await providers.send('apns', mobile, id), 'accepted');
  expectedSound = false;
  assert.equal(await providers.send('apns', { ...mobile, sound: false }, id), 'accepted');
  assert.equal(await providers.send('apns', mobile, id, false), 'accepted');
  expectedSound = true;
  apnsStatus = 429;
  await assert.rejects(providers.send('apns', mobile, id), /temporarily unavailable/);
  apnsStatus = 410;
  assert.equal(await providers.send('apns', mobile, id), 'expired');

  assert.equal(await providers.send('xiaomi', mobile, id), 'accepted');
  expectedChannel = 'test-channel_silent';
  assert.equal(await providers.send('xiaomi', { ...mobile, sound: false }, id), 'accepted');
  assert.equal(await providers.send('xiaomi', mobile, id, false), 'accepted');
  expectedChannel = 'test-channel';
  xiaomiCode = 10001;
  await assert.rejects(providers.send('xiaomi', mobile, id), /temporarily unavailable/);
  xiaomiCode = 66007;
  assert.equal(await providers.send('xiaomi', mobile, id), 'expired');

  assert.equal(await providers.send('web', target, id), 'accepted');
  webStatus = 503;
  await assert.rejects(providers.send('web', target, id), /temporarily unavailable/);
  webStatus = 404;
  assert.equal(await providers.send('web', target, id), 'expired');
  assert.equal(await providers.send('web', { ...target, endpoint: 'https://127.0.0.1/' }, id), 'disabled');
  assert.equal(browser.mock.callCount(), 3);
});
