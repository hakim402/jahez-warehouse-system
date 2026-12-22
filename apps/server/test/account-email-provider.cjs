const assert = require('node:assert/strict');
const { test } = require('node:test');
const nodemailer = require('nodemailer');
const { AccountEmailProvider } = require('../dist/modules/auth/account-email.provider');
const { renderStaffInvitationEmail } = require('../dist/modules/settings/staff-invitation-email');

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
const subject = 'Reset your Jahez Office password';
const message = 'Use the synthetic recovery link.';
const logo = { filename: 'logo.png', content: Buffer.from('synthetic image'), contentType: 'image/png', cid: 'logo@example.test' };
const markup = { html: '<img src="cid:logo@example.test" alt="">', inlineImages: [logo] };

test('Hostinger authenticates over TLS using the mailbox as sender and masks delivery errors', async t => {
  configure(t, {
    ACCOUNT_EMAIL_PROVIDER: 'hostinger', ACCOUNT_EMAIL_SMTP_USER: 'info@example.test',
    ACCOUNT_EMAIL_SMTP_PASSWORD: ' synthetic$credential ', ACCOUNT_EMAIL_RESEND_KEY: 'other-synthetic-key',
    ACCOUNT_EMAIL_FROM: 'other-sender@example.test',
  });
  let rejected = false;
  const messages = [];
  const smtp = t.mock.method(nodemailer, 'createTransport', options => {
    assert.equal(options.host, 'smtp.hostinger.com');
    assert.equal(options.port, 465);
    assert.equal(options.secure, true);
    assert.deepEqual(options.tls, { minVersion: 'TLSv1.2', rejectUnauthorized: true });
    assert.deepEqual(options.auth, { user: 'info@example.test', pass: ' synthetic$credential ' });
    return { sendMail: async mail => {
      messages.push(mail);
      if (rejected) throw new Error('Synthetic provider error containing private fields');
      return { accepted: [recipient] };
    } };
  });
  const fetch = t.mock.method(globalThis, 'fetch', async () => assert.fail('Resend should not be called'));
  const mail = new AccountEmailProvider();
  assert.equal(mail.available, true);
  await mail.send(recipient, subject, message);
  await mail.send(recipient, subject, message, markup);
  const plain = { from: { name: 'Jahez', address: 'info@example.test' },
    to: { name: '', address: recipient }, subject, text: message };
  assert.deepEqual(messages, [plain, { ...plain, html: markup.html, attachments: [logo] }]);
  rejected = true;
  await assert.rejects(mail.send(recipient, subject, message), { message: 'Could not send account email. Try again later.' });
  assert.equal(smtp.mock.callCount(), 3);
  assert.equal(fetch.mock.callCount(), 0);
  delete process.env.ACCOUNT_EMAIL_SMTP_PASSWORD;
  assert.equal(mail.available, false);
  await assert.rejects(mail.send(recipient, subject, message), { message: 'Account email is unavailable' });
  assert.equal(smtp.mock.callCount(), 3);
  assert.equal(fetch.mock.callCount(), 0);
});

test('Resend accepts plain-text and branded mail payloads and requires credentials', async t => {
  configure(t, {});
  const mail = new AccountEmailProvider();
  assert.equal(mail.available, false);
  await assert.rejects(mail.send(recipient, subject, message), { message: 'Account email is unavailable' });

  process.env.ACCOUNT_EMAIL_RESEND_KEY = 'synthetic-key';
  process.env.ACCOUNT_EMAIL_FROM = 'Jahez <info@example.test>';
  const messages = [];
  const fetch = t.mock.method(globalThis, 'fetch', async (url, options) => {
    assert.equal(url, 'https://api.resend.com/emails');
    assert.equal(options.headers.Authorization, 'Bearer synthetic-key');
    messages.push(JSON.parse(options.body));
    return Response.json({ id: 'synthetic-id' });
  });
  assert.equal(mail.available, true);
  await mail.send(recipient, subject, message);
  await mail.send(recipient, subject, message, markup);
  const plain = { from: 'Jahez <info@example.test>', to: [recipient], subject, text: message };
  assert.deepEqual(messages, [plain, { ...plain, html: markup.html, attachments: [{
    filename: logo.filename, content: logo.content.toString('base64'), content_type: logo.contentType, content_id: logo.cid,
  }] }]);
  assert.equal(fetch.mock.callCount(), 2);
});

test('invitation mail has a safe HTML link, an attached Jahez mark and an equivalent text part', async () => {
  const link = new URL('https://office.example.test/accept-invitation#token=synthetic-preview-link');
  const company = '<b>Jahez & Company</b>';
  const expiresAt = new Date('2026-12-30T09:00:00Z');
  const office = await renderStaffInvitationEmail({ company, role: 'owner', phone: '+12025550187', expiresAt, link });
  const worker = await renderStaffInvitationEmail({ company, role: 'worker', phone: null, expiresAt, link });
  assert.equal(office.subject, 'Your Jahez Office invitation');
  assert.ok(office.markup.html.includes('Company</span>'));
  assert.ok(office.markup.html.includes('&lt;b&gt;Jahez &amp; Company&lt;/b&gt;'));
  assert.ok(!office.markup.html.includes(company));
  assert.ok(office.text.includes('+12025550187'));
  assert.equal(worker.subject, 'Your Jahez Worker Mobile invitation');
  assert.ok(worker.text.includes('with this email address and the password you create.'));
  for (const email of [office, worker]) {
    assert.ok(email.text.includes('Expires 30 December 2026 at 5:00 PM China time'));
    assert.ok(email.markup.html.includes('Expires 30 December 2026 at 5:00 PM China time'));
    assert.ok(email.text.includes(`Accept invitation: ${link.href}`));
    assert.ok(email.markup.html.includes(`href="${link.href}"`));
    const [image] = email.markup.inlineImages;
    assert.equal(image.contentType, 'image/png');
    assert.equal(image.content.toString('hex', 0, 8), '89504e470d0a1a0a');
    const transport = nodemailer.createTransport({ streamTransport: true, buffer: true });
    const built = await transport.sendMail({
      from: 'Jahez <info@example.test>', to: recipient, subject: email.subject,
      text: email.text, html: email.markup.html, attachments: email.markup.inlineImages,
    });
    const mime = built.message.toString();
    assert.match(mime, /Content-Type: multipart\/alternative/);
    assert.match(mime, /Content-Type: multipart\/related/);
    assert.match(mime, /Content-ID: <invitation-mark@jahez\.online>/);
  }
});
