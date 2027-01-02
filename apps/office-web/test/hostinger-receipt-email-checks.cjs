const assert = require('node:assert/strict');
const { once } = require('node:events');
const { createServer } = require('node:net');
const { prepareDocumentEmail } = require('./document-email-checks.cjs');

async function withLocalSmtp(nodemailer, run) {
  const attempts = [];
  const replies = new Map();
  const server = createServer(socket => {
    socket.setEncoding('utf8');
    socket.write('220 mail.example.test SMTP ready\r\n');
    let pending = '', recipient, data;
    socket.on('error', () => {});
    socket.on('data', chunk => {
      pending += chunk;
      let newline;
      while ((newline = pending.indexOf('\r\n')) >= 0) {
        const line = pending.slice(0, newline);
        pending = pending.slice(newline + 2);
        if (data) {
          if (line !== '.') {
            data.push(line);
            continue;
          }
          const response = replies.get(recipient)?.shift() ?? '250 Message accepted';
          attempts.push({ recipient, contents: data.join('\r\n').replace(/\r\n[\t ]+/g, ' '), response });
          data = undefined;
          if (response === 'disconnect') socket.destroy();
          else socket.write(response + '\r\n');
        } else if (/^(?:EHLO|HELO) /.test(line)) {
          socket.write('250 mail.example.test\r\n');
        } else if (line.startsWith('MAIL FROM:')) {
          socket.write('250 Sender accepted\r\n');
        } else if (line.startsWith('RCPT TO:')) {
          recipient = /<([^>]+)>/.exec(line)?.[1];
          socket.write('250 Recipient accepted\r\n');
        } else if (line === 'DATA') {
          data = [];
          socket.write('354 End with a dot\r\n');
        } else if (line === 'QUIT') {
          socket.end('221 Bye\r\n');
        } else {
          socket.write('500 Unsupported command\r\n');
        }
      }
    });
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const original = nodemailer.createTransport;
  nodemailer.createTransport = config => {
    assert.equal(config.host, 'smtp.hostinger.com');
    assert.equal(config.port, 465);
    assert.equal(config.secure, true);
    assert.deepEqual(config.tls, { minVersion: 'TLSv1.2', rejectUnauthorized: true });
    assert.equal(config.auth.user, 'info@example.test');
    assert.equal(config.disableUrlAccess, true);
    assert.equal(config.disableFileAccess, true);
    return original({ host: '127.0.0.1', port: server.address().port, secure: false,
      ignoreTLS: true, socketTimeout: 2_500, disableFileAccess: true, disableUrlAccess: true });
  };
  try {
    await run({ attempts, replies });
  } finally {
    nodemailer.createTransport = original;
    server.close();
    await once(server, 'close');
  }
}

async function checkHostingerReceiptEmail(api, fixture, pool, sweep, nodemailer) {
  Object.assign(process.env, { DOCUMENT_EMAIL_PROVIDER: 'hostinger', DOCUMENT_EMAIL_ENABLED: 'false',
    ACCOUNT_EMAIL_SMTP_USER: 'info@example.test', ACCOUNT_EMAIL_SMTP_PASSWORD: 'synthetic', DOCUMENT_EMAIL_WEBHOOK_SECRET: '' });
  const { token, worker, other, warehouse, order, root, receiptPath, approve, waitForJob, readReceipt, voucher } =
    await prepareDocumentEmail(api, fixture, pool);
  const later = job => pool.query('UPDATE document_email_deliveries SET due_at=now() WHERE document_job_id=$1', [job.id]);
  const requeue = (receipt, recipient, status) => api(receiptPath(receipt), { token, status, json: { recipient } });

  await withLocalSmtp(nodemailer, async ({ attempts, replies }) => {
    const disabled = await approve('held@example.test');
    assert.equal((await readReceipt(disabled)).reason, 'sending_disabled');
    await requeue(disabled, 'held@example.test', 503);
    await voucher(disabled);

    process.env.DOCUMENT_EMAIL_ENABLED = 'true';
    const missing = await approve(null);
    assert.equal((await readReceipt(missing)).reason, 'missing_email');
    const automatic = await approve('automatic@example.test', '');
    const ready = await voucher(automatic);
    await Promise.all([sweep(), sweep()]);
    const actual = await readReceipt(automatic);
    assert.deepEqual([actual.status, actual.transport, actual.sendingEnabled, actual.canRecover], ['accepted', 'hostinger', true, false]);
    await requeue(automatic, 'automatic@example.test', 409);
    await api(receiptPath(automatic), { token: worker.accessToken, status: 403 });
    await api(receiptPath(automatic), { token: other.accessToken, status: [403, 404] });
    assert.equal(attempts.length, 1);
    const sent = attempts[0];
    assert.equal(sent.recipient, 'automatic@example.test');
    assert.match(sent.contents, /From: Jahez <info@example.test>/);
    assert.match(sent.contents, /Subject: Jahez goods receipt/);
    assert.match(sent.contents, /Message-ID: <jahez-receipt\.[\da-f-]+@example\.test>/);
    const attachment = sent.contents.split(/\r\n--/).find(part => part.includes('Content-Type: application/pdf'));
    assert.ok(attachment.includes(ready.fileName));
    assert.deepEqual(Buffer.from(attachment.split('\r\n\r\n')[1], 'base64'),
      await api('/exports/' + ready.id + '/file', { token, binary: true }));
    assert.equal((await readReceipt(disabled)).status, 'held');

    const transient = await approve('temporary@example.test');
    const transientFile = await voucher(transient);
    replies.set('temporary@example.test', ['451 Try again later']);
    await sweep();
    const transientStatus = await readReceipt(transient);
    assert.deepEqual([transientStatus.status, transientStatus.reason], ['queued', 'provider_retry']);
    await later(transientFile);
    await sweep();
    const retried = attempts.filter(message => message.recipient === 'temporary@example.test');
    assert.equal(retried.length, 2);
    assert.equal(retried[0].contents.match(/^Message-ID:.+$/m)[0], retried[1].contents.match(/^Message-ID:.+$/m)[0]);
    assert.equal((await readReceipt(transient)).status, 'accepted');

    const permanent = await approve('rejected@example.test');
    await voucher(permanent);
    replies.set('rejected@example.test', ['550 Recipient rejected']);
    await sweep();
    const rejected = await readReceipt(permanent);
    assert.deepEqual([rejected.status, rejected.reason, rejected.canRecover], ['failed', 'provider_rejected', true]);
    await requeue(permanent, 'corrected@example.test', 200);
    await sweep();
    assert.equal((await readReceipt(permanent)).status, 'accepted');

    const ambiguous = await approve('ambiguous@example.test');
    const ambiguousFile = await voucher(ambiguous);
    replies.set('ambiguous@example.test', ['disconnect']);
    await sweep();
    await later(ambiguousFile);
    await sweep();
    assert.equal(attempts.filter(message => message.recipient === 'ambiguous@example.test').length, 1);
    assert.equal((await readReceipt(ambiguous)).status, 'uncertain');
    await requeue(ambiguous, 'ambiguous@example.test', 409);

    const interrupted = await approve('interrupted@example.test');
    const interruptedFile = await voucher(interrupted);
    const { rows: [claimed] } = await pool.query("SELECT * FROM claim_document_email('hostinger')");
    assert.equal(claimed.recipient, 'interrupted@example.test');
    await later(interruptedFile);
    assert.equal((await pool.query('SELECT * FROM claim_document_email()')).rowCount, 0);
    await sweep();
    assert.equal((await readReceipt(interrupted)).status, 'uncertain');
    assert.ok(!attempts.some(message => message.recipient === 'interrupted@example.test'));

    const workbook = await api('/exports', { token, status: 201, json: {
      warehouseId: warehouse, kind: 'purchase_order', filters: { orderId: order.id },
    } });
    await waitForJob(() => api('/exports/' + workbook.id, { token }));
    const supplierPath = root + '/orders/' + order.id + '/workbooks/' + workbook.id + '/email';
    assert.equal((await api(supplierPath, { token })).sendingEnabled, false);
    await api(supplierPath, { token, status: 503, json: { recipient: 'supplier@example.test' } });
    await pool.query("UPDATE parties SET email='customer-pdf@example.test' WHERE id=$1", [fixture.customer]);
    const orderPdf = await api('/exports', { token, status: 201, json: {
      warehouseId: warehouse, kind: 'purchase_order_pdf', filters: { orderId: order.id },
    } });
    const readyOrderPdf = await waitForJob(() => api('/exports/' + orderPdf.id, { token }));
    const orderPdfPath = root + '/orders/' + order.id + '/workbooks/' + orderPdf.id + '/email';
    assert.equal((await api(orderPdfPath, { token })).sendingEnabled, true);
    const requestPdf = () => api(orderPdfPath, { token, status: 200, json: { recipient: 'customer-pdf@example.test' } });
    await Promise.all([requestPdf(), requestPdf()]);
    replies.set('customer-pdf@example.test', ['550 Recipient rejected']);
    await sweep();
    assert.equal((await api(orderPdfPath, { token })).canRecover, true);
    await Promise.all([requestPdf(), requestPdf()]);
    await sweep();
    assert.equal((await api(orderPdfPath, { token })).status, 'accepted');
    const orderMessages = attempts.filter(row => row.recipient === 'customer-pdf@example.test');
    assert.equal(orderMessages.length, 2);
    assert.match(orderMessages[1].contents, /Content-Type: text\/html/);
    assert.ok(orderMessages[1].contents.includes('Content-ID: <purchase-order-mark@jahez.online>'));
    assert.ok(orderMessages[1].contents.includes('jahez-mark.png'));
    const orderAttachment = orderMessages[1].contents.split(/\r\n--/).find(part => part.includes('Content-Type: application/pdf'));
    assert.ok(orderAttachment.includes(readyOrderPdf.fileName));
    assert.deepEqual(Buffer.from(orderAttachment.split('\r\n\r\n')[1], 'base64'),
      await api('/exports/' + orderPdf.id + '/file', { token, binary: true }));
    await requestPdf();
    await sweep();
    assert.equal(attempts.filter(row => row.recipient === 'customer-pdf@example.test').length, 2);
    const categories = (await api('/expense-categories', { token })).categories;
    const expense = await api('/expenses', { token, status: 201, json: {
      clientOperationId: require('node:crypto').randomUUID(), warehouseId: warehouse, categoryId: categories[0].id,
      amount: '75.50', currency: 'CNY', expenseDate: '2027-01-02', noInvoiceNote: 'Synthetic expense statement',
    } });
    const expenseJob = await api('/exports', { token, status: 201, json: {
      warehouseId: warehouse, kind: 'expense_pdf', filters: { expenseId: expense.id },
    } });
    const readyExpense = await waitForJob(() => api('/exports/' + expenseJob.id, { token }));
    const expensePath = root + '/expenses/' + expense.id + '/documents/' + expenseJob.id + '/email';
    await api(expensePath, { token, status: 200, json: { recipient: 'expense@example.test' } });
    await sweep();
    assert.equal((await api(expensePath, { token })).status, 'accepted');
    const expenseMessages = attempts.filter(message => message.recipient === 'expense@example.test');
    assert.equal(expenseMessages.length, 1);
    assert.match(expenseMessages[0].contents, /Content-Type: text\/html/);
    const expenseAttachment = expenseMessages[0].contents.split(/\r\n--/).find(part => part.includes('Content-Type: application/pdf'));
    assert.ok(expenseAttachment.includes(readyExpense.fileName));
    assert.deepEqual(Buffer.from(expenseAttachment.split('\r\n\r\n')[1], 'base64'), await api('/exports/' + expenseJob.id + '/file', { token, binary: true }));
    await api(expensePath, { token, status: 200, json: { recipient: 'expense@example.test' } });
    await sweep();
    assert.equal(attempts.filter(message => message.recipient === 'expense@example.test').length, 1);
    console.log('PASS Hostinger expense PDF: private attachment, branded HTML, explicit one-off recipient and duplicate prevention.');
    console.log('PASS Hostinger purchase-order PDF attachment, explicit queue, safe rejected-send recovery and duplicate prevention.');
  });
  process.env.DOCUMENT_EMAIL_ENABLED = 'false';
  console.log('PASS Hostinger SMTP: automatic approval, exact private PDF, duplicate prevention, definitive retry, ambiguous and expired leases, tenant scope and supplier exclusion.');
}

module.exports = { checkHostingerReceiptEmail };
