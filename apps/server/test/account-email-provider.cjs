const assert = require('node:assert/strict');
const { test } = require('node:test');
const nodemailer = require('nodemailer');
const { AccountEmailProvider } = require('../dist/modules/auth/account-email.provider');

const envKeys = ['ACCOUNT_EMAIL_PROVIDER', 'ACCOUNT_EMAIL_SMTP_USER', 'ACCOUNT_EMAIL_SMTP_PASSWORD',
  'ACCOUNT_EMAIL_RESEND_KEY', 'ACCOUNT_EMAIL_FROM'];

function configure(t, env) {
  const previous = Object.fromEntries(envKeys.map(key => [key, process.env[key]]));
  for (const key of envKeys) delete process.env[key];
  Object.assign(process.env, env);
  t.after(() => {
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
  });
}

const recipient = 'worker@example.test';
const subject = 'Verify your Jahez Worker sign-in email';
const message = 'Use the synthetic code.';

test('Hostinger authenticates over TLS using the mailbox as sender and masks delivery errors', async t => {
  configure(t, {
    ACCOUNT_EMAIL_PROVIDER: 'hostinger', ACCOUNT_EMAIL_SMTP_USER: 'info@example.test',
    ACCOUNT_EMAIL_SMTP_PASSWORD: ' synthetic$credential ', ACCOUNT_EMAIL_RESEND_KEY: 'other-synthetic-key',
    ACCOUNT_EMAIL_FROM: 'other-sender@example.test',
  });
  let rejected = false;
  const smtp = t.mock.method(nodemailer, 'createTransport', options => {
    assert.equal(options.host, 'smtp.hostinger.com');
    assert.equal(options.port, 465);
    assert.equal(options.secure, true);
    assert.deepEqual(options.tls, { minVersion: 'TLSv1.2', rejectUnauthorized: true });
    assert.deepEqual(options.auth, { user: 'info@example.test', pass: ' synthetic$credential ' });
    return { sendMail: async mail => {
      assert.deepEqual(mail, { from: { name: 'Jahez', address: 'info@example.test' },
        to: { name: '', address: recipient }, subject, text: message });
      if (rejected) throw new Error('Synthetic provider error containing private fields');
      return { accepted: [recipient] };
    } };
  });
  const fetch = t.mock.method(globalThis, 'fetch', async () => assert.fail('Resend should not be called'));
  const mail = new AccountEmailProvider();
  assert.equal(mail.available, true);
  await mail.send(recipient, subject, message);
  rejected = true;
  await assert.rejects(mail.send(recipient, subject, message), { message: 'Could not send account email. Try again later.' });
  assert.equal(smtp.mock.callCount(), 2);
  assert.equal(fetch.mock.callCount(), 0);
  delete process.env.ACCOUNT_EMAIL_SMTP_PASSWORD;
  assert.equal(mail.available, false);
  await assert.rejects(mail.send(recipient, subject, message), { message: 'Account email is unavailable' });
  assert.equal(smtp.mock.callCount(), 2);
  assert.equal(fetch.mock.callCount(), 0);
});

test('verification remains disabled without credentials and the existing Resend configuration remains compatible', async t => {
  configure(t, {});
  const mail = new AccountEmailProvider();
  assert.equal(mail.available, false);
  await assert.rejects(mail.send(recipient, subject, message), { message: 'Account email is unavailable' });

  process.env.ACCOUNT_EMAIL_RESEND_KEY = 'synthetic-key';
  process.env.ACCOUNT_EMAIL_FROM = 'Jahez <info@example.test>';
  const fetch = t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(url, 'https://api.resend.com/emails');
    assert.equal(options.headers.Authorization, 'Bearer synthetic-key');
    assert.deepEqual(JSON.parse(options.body), { from: 'Jahez <info@example.test>', to: [recipient], subject, text: message });
    return Response.json({ id: 'synthetic-id' });
  });
  assert.equal(mail.available, true);
  await mail.send(recipient, subject, message);
  assert.equal(fetch.mock.callCount(), 1);
});
