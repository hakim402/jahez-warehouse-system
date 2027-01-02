// Local integration smoke. Each run owns a fresh database, role, and private storage directory.
const assert = require('node:assert/strict');
const { createHash, createHmac, randomBytes, randomUUID } = require('node:crypto');
const { copyFile, mkdir, mkdtemp, readdir, readFile, rm } = require('node:fs/promises');
const { createRequire } = require('node:module');
const { tmpdir } = require('node:os');
const { join } = require('node:path');
const { setTimeout: delay } = require('node:timers/promises');

const server = createRequire(join(__dirname, '../../server/package.json'));
server('reflect-metadata');
const { Client, Pool } = server('pg');
const { Workbook } = server('exceljs');
const sharp = server('sharp');
const { io } = server('socket.io-client');
const { NestFactory } = server('@nestjs/core');
const { runMigrations } = server('./dist/platform/migrator');
const { checkHeldReceiving } = require('../../server/test/held-receipt-workflow.cjs');
const { checkReceivingDiscrepancies } = require('../../server/test/receiving-discrepancy-workflow.cjs');
const { approvalDetails } = require('../../server/test/receipt-approval-fixture.cjs');
const { checkApprovalAccountability } = require('../../server/test/receipt-approval-accountability.cjs');
const { checkStaffNotifications } = require('../../server/test/staff-notification-workflow.cjs');
const { checkWhatsApp } = require('../../server/test/whatsapp-workflow.cjs');
const { checkReceiptDocuments } = require('../../server/test/receipt-documents.cjs');
const { checkReview } = require('../../server/test/receipt-review-workflow.cjs');
const { hashPassword } = server('./dist/modules/auth/password');

const xlsxType = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const source = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=', 'base64');

async function poll(read, ready, label, timeout = 25_000) {
  const deadline = Date.now() + timeout;
  while (Date.now() < deadline) {
    const result = await read();
    if (ready(result)) return result;
    assert.notEqual(result.status, 'failed', label + ' failed');
    await delay(250);
  }
  throw new Error(label + ' timed out');
}

function makeApi(origin) {
  return async function request(path, { token, json, form, method, status = 200, binary = false, headers = {}, timeout = 8_000 } = {}) {
    const response = await fetch(origin + '/api/v1' + path, {
      method: method ?? (json || form ? 'POST' : 'GET'),
      headers: { ...headers, ...(token ? { Authorization: 'Bearer ' + token } : {}), ...(json ? { 'Content-Type': 'application/json' } : {}) },
      body: json ? JSON.stringify(json) : form,
      signal: AbortSignal.timeout(timeout),
    });
    const expected = Array.isArray(status) ? status.includes(response.status) : response.status === status;
    const label = (method ?? (json || form ? 'POST' : 'GET')) + ' ' + path + (expected ? '' : ' ' + await response.clone().text());
    if (Array.isArray(status)) assert.ok(status.includes(response.status), label + ' HTTP ' + response.status);
    else assert.equal(response.status, status, label);
    return response.status === 204 ? undefined : binary ? Buffer.from(await response.arrayBuffer()) : response.json();
  };
}

async function seed(pool, browserWarehouseId) {
  const company = randomUUID(), otherCompany = randomUUID();
  const warehouse = browserWarehouseId ?? randomUUID(), otherWarehouse = randomUUID(), unassigned = randomUUID();
  const supplier = randomUUID(), customer = randomUUID(), product = randomUUID();
  const password = randomBytes(20).toString('hex');
  await pool.query('INSERT INTO companies(id,name) VALUES($1,$2),($3,$4)', [company, 'Synthetic pilot', otherCompany, 'Other company']);
  for (const [id, tenant, code] of [[warehouse, company, 'PILOT'], [unassigned, company, 'UNASSIGNED'], [otherWarehouse, otherCompany, 'OTHER']]) {
    await pool.query('INSERT INTO warehouses(id,tenant_id,name,code) VALUES($1,$2,$3,$3)', [id, tenant, code]);
  }
  for (const [phone, role, tenant, scope] of [
    ['0001', 'owner', company, warehouse], ['0002', 'trader', company, warehouse],
    ['0003', 'worker', company, warehouse], ['0004', 'owner', otherCompany, otherWarehouse],
    ['0005', 'worker', company, warehouse], ['0006', 'trader', company, unassigned],
  ]) {
    const id = randomUUID();
    await pool.query('INSERT INTO users(id,tenant_id,name,phone,role,password_hash) VALUES($1,$2,$3,$4,$3,$5)',
      [id, tenant, role, phone, hashPassword(password)]);
    await pool.query('INSERT INTO memberships(tenant_id,user_id,warehouse_id) VALUES($1,$2,$3)', [tenant, id, scope]);
  }
  await pool.query("INSERT INTO parties(id,tenant_id,name,type) VALUES($1,$2,'Sample supplier','supplier'),($3,$2,'Sample customer','customer')", [supplier, company, customer]);
  const productPhoto = 'https://catalog.example.invalid/synthetic-item.png';
  await pool.query("INSERT INTO products(id,tenant_id,name_en,name_ar,name_cn,model_no,photo_url) VALUES($1,$2,'Synthetic item','منتج تجريبي','测试商品','ORDERED-40',$3)",
    [product, company, productPhoto]);
  return { warehouse, unassigned, supplier, customer, product, password, productPhoto };
}

function catalogPhoto(format = 'png', width = 32, height = 24) {
  return sharp({ create: { width, height, channels: 3, background: '#7b57fc' } }).toFormat(format).toBuffer();
}

async function checkCatalogPhotos(api, { owner, trader, worker, other, warehouse, unassigned }) {
  const source = await catalogPhoto();
  function photoForm(bytes, name = 'Upload sample') {
    const form = new FormData();
    form.set('nameEn', name);
    form.set('nameAr', '');
    form.set('nameCn', '');
    form.set('modelNo', 'UPLOAD-01');
    form.set('sku', ' UPLOAD-SKU ');
    form.set('photoUrl', '');
    form.set('photo', new Blob([bytes], { type: 'image/png' }), 'product.png');
    return form;
  }
  await api('/products', { token: worker, form: photoForm(source), status: 403 });
  await api('/products', { token: owner, form: photoForm(Buffer.from('invalid')), status: 400 });
  const created = await api('/products', { token: trader, form: photoForm(source), status: 201 });
  assert.equal(created.modelNo, 'UPLOAD-01');
  assert.equal(created.sku, 'UPLOAD-SKU');
  assert.match(created.photoUrl, /^\/api\/v1\/products\/photos\/[0-9a-f]{64}$/);
  const image = created.photoUrl.slice('/api/v1'.length);
  assert.deepEqual(await api(image, { token: owner, binary: true }), source);
  await api(image, { status: 401 });
  await api(image, { token: worker, status: 403 });
  await api(image, { token: other, status: 404 });
  const workerPhoto = '/stock/product-photos/' + image.split('/').at(-1);
  await api(workerPhoto + '?warehouseId=' + warehouse, { token: worker, status: 404 });
  await api(workerPhoto + '?warehouseId=' + unassigned, { token: worker, status: 403 });
  await api(workerPhoto + '?warehouseId=' + warehouse, { token: other, status: 403 });
  await api(workerPhoto + '?warehouseId=' + warehouse, { status: 401 });
  const path = '/products/' + created.id;
  const link = 'https://catalog.example.invalid/replacement.png';
  const linked = await api(path, { token: owner, method: 'PATCH', json: { photoUrl: link } });
  assert.equal(linked.photoUrl, link);
  assert.equal(linked.sku, created.sku);
  const restored = await api(path, { token: owner, method: 'PATCH', form: photoForm(source, 'Upload edited') });
  assert.equal(restored.photoUrl, created.photoUrl);
  assert.equal(restored.nameEn, 'Upload edited');
  await api(path, { token: owner, method: 'PATCH', form: photoForm(Buffer.from('invalid')), status: 400 });
  assert.equal((await api(path, { token: owner })).photoUrl, created.photoUrl);
  assert.equal((await api(path, { token: owner, method: 'PATCH', json: { photoUrl: null } })).photoUrl, null);
  assert.deepEqual(await api(image, { token: owner, binary: true }), source);

  for (const format of ['jpeg', 'webp', 'gif', 'avif', 'tiff']) {
    const bytes = await catalogPhoto(format, 2400, 1800);
    const saved = await api(path, { token: owner, method: 'PATCH', form: photoForm(bytes) });
    const optimized = await api(saved.photoUrl.slice('/api/v1'.length), { token: owner, binary: true });
    const meta = await sharp(optimized).metadata();
    assert.ok(['jpeg', 'png'].includes(meta.format));
    assert.deepEqual([meta.width, meta.height], [1600, 1200]);
  }
  await api(path, { token: trader, method: 'DELETE', status: 403 });
  await api(path, { token: other, method: 'DELETE', status: 404 });
  await api(path, { token: owner, method: 'DELETE', status: 204 });
  await api(path, { token: owner, status: 404 });
  assert.deepEqual(await api(image, { token: owner, binary: true }), source);

  for (const type of ['supplier', 'customer']) {
    const record = await api('/parties', { token: owner, json: { type, name: 'Catalog delete sample' }, status: 201 });
    const party = '/parties/' + record.id;
    await api(party, { token: trader, method: 'DELETE', status: 403 });
    await api(party, { token: other, method: 'DELETE', status: 404 });
    await api(party, { token: owner, method: 'DELETE', status: 204 });
    await api(party, { token: owner, status: 404 });
  }
}

async function checkTrash(api, { owner, trader, other, trash }) {
  const source = await catalogPhoto('png', 39, 29);
  const create = name => {
    const form = new FormData();
    form.set('nameEn', name);
    form.set('photo', new Blob([source], { type: 'image/png' }), 'trash.png');
    return api('/products', { token: owner, form, status: 201 });
  };
  const records = async token => (await api('/trash', { token })).items;
  const restore = (id, token, status = 201) => api('/trash/' + id + '/restore', { token, method: 'POST', status });
  const remove = (id, token, status = 204) => api('/trash/' + id, { token, method: 'DELETE', status });
  const photoRecord = await create('Trash photo fixture');
  const otherRecord = await create('Second product using the same photo');
  const url = '/products/' + photoRecord.id;
  const image = photoRecord.photoUrl.slice('/api/v1'.length);
  await api('/trash', { token: trader, status: 403 });
  await api(url, { token: trader, method: 'PATCH', json: { photoUrl: null } });
  const photoItem = (await records(owner)).find(row => row.kind === 'product_photo' && row.name === photoRecord.nameEn);
  assert.ok(photoItem);
  assert.equal(Date.parse(photoItem.expiresAt) - Date.parse(photoItem.deletedAt), 30 * 24 * 60 * 60 * 1000);
  assert.equal((await records(other)).length, 0);
  await restore(photoItem.id, other, 404);
  await restore(photoItem.id, trader, 403);
  await remove(photoItem.id, other, 404);
  await remove(photoItem.id, trader, 403);
  await remove(photoItem.id, undefined, 401);
  await remove('invalid', owner, 400);
  await restore(photoItem.id, owner);
  assert.equal((await api(url, { token: owner })).photoUrl, photoRecord.photoUrl);
  await api(url, { token: owner, method: 'DELETE', status: 204 });
  await api(url, { token: owner, status: 404 });
  let item = (await records(owner)).find(row => row.kind === 'product' && row.name === photoRecord.nameEn);
  await restore(item.id, owner);
  assert.deepEqual(await api(image, { token: owner, binary: true }), source);
  assert.equal((await api(url, { token: owner })).id, photoRecord.id);
  await api(url, { token: owner, method: 'DELETE', status: 204 });
  item = (await records(owner)).find(row => row.kind === 'product' && row.name === photoRecord.nameEn);
  await trash.expire(item.id);
  await restore(item.id, owner, 404);
  await remove(item.id, owner, 404);
  await trash.purge();
  assert.equal((await records(owner)).some(row => row.id === item.id), false);
  await trash.assertPurged(item.id, photoRecord.id, photoRecord.tenantId);
  // The active product still owns this exact image. After permanent deletion of its last reference the blob can go.
  assert.deepEqual(await api(image, { token: owner, binary: true }), source);
  await api('/products/' + otherRecord.id, { token: owner, method: 'DELETE', status: 204 });
  const last = (await records(owner)).find(row => row.kind === 'product' && row.name === otherRecord.nameEn);
  assert.deepEqual((await api('/trash?kind=product&search=SECOND', { token: owner })).items.map(entry => entry.id), [last.id]);
  assert.deepEqual((await api('/trash?kind=customer&search=SECOND', { token: owner })).items, []);
  await api('/trash?kind=unknown', { token: owner, status: 400 });
  await Promise.all([remove(last.id, owner, [204, 404]), remove(last.id, owner, [204, 404])]);
  await restore(last.id, owner, 404);
  await trash.assertPurged(last.id, otherRecord.id, otherRecord.tenantId);
  await trash.assertManualAudit(otherRecord.id, otherRecord.tenantId);
  await api(image, { token: owner, status: 404 });

  const racing = await create('Concurrent restore and deletion');
  await api('/products/' + racing.id, { token: owner, method: 'DELETE', status: 204 });
  const entry = (await records(owner)).find(row => row.name === racing.nameEn);
  const [restored] = await Promise.all([restore(entry.id, owner, [201, 404]), remove(entry.id, owner, [204, 404])]);
  await api('/products/' + racing.id, { token: owner, status: restored.recordId ? 200 : 404 });
  await restore(entry.id, owner, 404);
  console.log('PASS Trash filtering, expiry, permanent deletion, shared photo protection, role and tenant scope, audit, repeat and restore races.');
}

async function checkCatalogFields(api, { owner, trader, worker, other }, fixture) {
  const sku = 'PILOT-001';
  const productPath = '/products/' + fixture.product;
  assert.equal((await api(productPath, { token: owner })).sku, null);
  await api(productPath, { token: owner, method: 'PATCH', json: { sku: 'X'.repeat(129) }, status: 400 });
  const product = await api('/products', { token: trader, json: { nameEn: 'SKU fixture', sku: ' ' + sku + ' ' }, status: 201 });
  assert.equal(product.sku, sku);
  for (const [path, method, json] of [
    ['/products', 'POST', { nameEn: 'Duplicate SKU fixture', sku: sku.toLowerCase() }],
    [productPath, 'PATCH', { sku: sku.toLowerCase() }],
  ]) {
    const duplicate = await api(path, { method, token: owner, json, status: 409 });
    assert.equal(duplicate.code, 'PRODUCT_SKU_EXISTS');
  }
  await api('/products', { token: other, json: { nameEn: 'Other tenant SKU fixture', sku }, status: 201 });
  assert.equal((await api(productPath, { token: owner })).sku, null);
  const productUrl = '/products/' + product.id;
  await api(productUrl, { token: owner, method: 'DELETE', status: 204 });
  const trashItem = (await api('/trash', { token: owner })).items.find(item => item.name === product.nameEn);
  const restoreUrl = '/trash/' + trashItem.id + '/restore';
  await api(productPath, { token: owner, method: 'PATCH', json: { sku } });
  await api(restoreUrl, { token: owner, method: 'POST', status: 409 });
  assert.equal((await api(productPath, { token: owner, method: 'PATCH', json: { sku: ' ' } })).sku, null);
  await api(restoreUrl, { token: owner, method: 'POST', status: 201 });
  assert.equal((await api(productUrl, { token: owner })).sku, sku);

  const number = '+12025550143';
  const email = 'shipping@example.test';
  const customerPath = '/parties/' + fixture.customer;
  const customer = await api(customerPath, { token: trader });
  assert.equal(customer.email, null);
  assert.equal(customer.defaultWhatsAppNumber, fixture.legacyWhatsApp ?? null);
  await api(customerPath, { token: trader, method: 'PATCH', json: { defaultWhatsAppNumber: '2025550143' }, status: 400 });
  await api(customerPath, { token: trader, method: 'PATCH', json: { email: 'invalid-email' }, status: 400 });
  await api(customerPath, { token: trader, method: 'PATCH', json: { wechatId: 'invalid-customer-contact' }, status: 400 });
  await api(customerPath, { token: trader, method: 'PATCH', json: { phone: '+12025550171' } });
  const contact = await api(customerPath, { token: trader, method: 'PATCH', json: {
    defaultWhatsAppNumber: number, email: ' ' + email + ' ',
  } });
  assert.equal(contact.defaultWhatsAppNumber, number);
  assert.equal(contact.email, email);
  assert.equal(contact.phone, '+12025550171');
  await api(customerPath, { token: worker, status: 403 });
  await api(customerPath, { token: other, status: 404 });
  const cleared = await api(customerPath, { token: trader, method: 'PATCH', json: { defaultWhatsAppNumber: null, email: ' ' } });
  assert.equal(cleared.defaultWhatsAppNumber, null);
  assert.equal(cleared.email, null);

  const supplier = await api('/parties', { token: trader, status: 201, json: {
    type: 'supplier', name: 'Supplier contact fixture', contactPerson: ' Contact Name ', wechatId: ' Sample-WeChat ',
    defaultWhatsAppNumber: number, email,
  } });
  const supplierPath = '/parties/' + supplier.id;
  assert.equal(supplier.contactPerson, 'Contact Name');
  assert.equal(supplier.wechatId, 'Sample-WeChat');
  assert.equal(supplier.defaultWhatsAppNumber, number);
  assert.equal(supplier.email, email);
  await api(supplierPath, { token: owner, method: 'DELETE', status: 204 });
  const partyItem = (await api('/trash', { token: owner })).items.find(item => item.name === supplier.name);
  await api('/trash/' + partyItem.id + '/restore', { token: owner, method: 'POST', status: 201 });
  const restored = await api(supplierPath, { token: trader });
  assert.equal(restored.contactPerson, supplier.contactPerson);
  assert.equal(restored.wechatId, supplier.wechatId);
  assert.equal(restored.defaultWhatsAppNumber, number);
  assert.equal(restored.email, email);
  const flipped = await api(supplierPath, { token: trader, method: 'PATCH', json: { type: 'customer' } });
  assert.equal(flipped.contactPerson, null);
  assert.equal(flipped.wechatId, null);
  assert.equal(flipped.defaultWhatsAppNumber, number);
  assert.equal(flipped.email, email);
}

async function checkPartyPhotos(api, { owner, trader, worker, other, trash }) {
  const source = await catalogPhoto('png', 43, 31);
  function upload(type, name, bytes = source) {
    const form = new FormData();
    const fields = { type, name, nameCn: '', shippingMark: '', phone: '', address: '',
      defaultWhatsAppNumber: '', contactPerson: '', wechatId: '', email: 'party@example.test', photoUrl: '' };
    for (const [key, value] of Object.entries(fields)) form.set(key, value);
    form.set('photo', new Blob([bytes], { type: 'image/png' }), 'party.png');
    return form;
  }
  const create = (form, token = trader, status = 201) => api('/parties', { form, token, status });
  const createForm = upload('customer', 'Customer photo fixture');
  await create(createForm, worker, 403);
  await create(upload('customer', 'Invalid party photo', Buffer.from('invalid image')), owner, 400);
  const customer = await create(createForm);
  const supplier = await create(upload('supplier', 'Supplier photo fixture'));
  const customerPath = '/parties/' + customer.id;
  const supplierPath = '/parties/' + supplier.id;
  assert.equal(customer.photoUrl, supplier.photoUrl);
  assert.equal(customer.email, 'party@example.test');
  const image = customer.photoUrl.slice('/api/v1'.length);
  assert.deepEqual(await api(image, { token: owner, binary: true }), source);
  await api(image, { token: worker, status: 403 });
  await api(image, { token: other, status: 404 });
  await api(supplierPath, { method: 'PATCH', form: upload('supplier', supplier.name), token: other, status: 404 });
  await api('/parties', { token: owner, json: { type: 'customer', name: 'Private URL fixture', photoUrl: customer.photoUrl }, status: 400 });

  const replacement = await catalogPhoto('png', 45, 33);
  const changed = await api(supplierPath, { method: 'PATCH', token: trader, form: upload('supplier', supplier.name, replacement) });
  assert.notEqual(changed.photoUrl, customer.photoUrl);
  const trashItem = async (record, kind) => {
    const { items } = await api('/trash', { token: owner });
    const item = items.find(item => item.kind === kind && item.name === record.name);
    assert.ok(item);
    return item;
  };
  const restore = (item, status = 201) => api('/trash/' + item.id + '/restore', { token: owner, method: 'POST', status });
  const oldPhoto = await trashItem(supplier, 'party_photo');
  await restore(oldPhoto, 409);
  await trash.expire(oldPhoto.id);
  await trash.purge();
  assert.deepEqual(await api(image, { token: owner, binary: true }), source);

  await api(customerPath, { method: 'DELETE', token: owner, status: 204 });
  const deleted = await trashItem(customer, 'customer');
  await restore(deleted);
  const preserved = await api(customerPath, { method: 'PATCH', token: trader, json: { address: 'Photo test address' } });
  assert.equal(preserved.photoUrl, customer.photoUrl);
  const clear = () => api(customerPath, { method: 'PATCH', token: trader, json: { photoUrl: null } });
  assert.equal((await clear()).photoUrl, null);
  await restore(await trashItem(customer, 'party_photo'));
  assert.equal((await api(customerPath, { token: trader })).photoUrl, customer.photoUrl);
  await clear();
  await trash.expire((await trashItem(customer, 'party_photo')).id);
  await trash.purge();
  await api(image, { token: owner, status: 404 });
  assert.deepEqual(await api(changed.photoUrl.slice('/api/v1'.length), { token: trader, binary: true }), replacement);
}

async function checkOfficeProfiles(api, { owner, trader, worker, other }) {
  const path = '/auth/profile';
  const photoPath = path + '/photo';
  const image = await catalogPhoto('webp', 800, 600);
  function form(bytes = image) {
    const data = new FormData();
    data.set('photo', new Blob([bytes], { type: 'image/webp' }), 'synthetic.webp');
    return data;
  }

  await api(path, { status: 401 });
  await api(path, { token: worker, status: 403 });
  await api(photoPath, { token: worker, form: form(), method: 'PUT', status: 403 });
  assert.equal((await api(path, { token: owner })).name, 'owner');
  await api(path, { token: owner, method: 'PATCH', json: { name: ' ' }, status: 400 });
  const changes = { name: ' Synthetic office owner ', role: 'worker', phone: 'ignored' };
  await api(path, { token: owner, method: 'PATCH', json: changes, status: 204 });
  assert.deepEqual(await api(path, { token: owner }), {
    name: 'Synthetic office owner', phone: '0001', role: 'owner', hasPhoto: false,
    signInEmail: null,
  });
  await api(photoPath, { token: owner, form: form(Buffer.from('unreadable')), method: 'PUT', status: 400 });
  await api(photoPath, { token: owner, form: form(), method: 'PUT', status: 204 });
  await api(photoPath, { token: owner, form: form(), method: 'PUT', status: 204 });
  assert.equal((await api(path, { token: owner })).hasPhoto, true);
  const metadata = await sharp(await api(photoPath, { token: owner, binary: true })).metadata();
  assert.equal(metadata.width, 512);
  assert.equal(metadata.height, 384);
  for (const token of [trader, other]) {
    assert.equal((await api(path, { token })).hasPhoto, false);
    await api(photoPath, { token, status: 404 });
  }
  await api(photoPath, { token: trader, form: form(), method: 'PUT', status: 204 });
  const team = (await api('/users', { token: owner })).users;
  const traderRow = team.find(user => user.phone === '0002');
  const workerRow = team.find(user => user.phone === '0003');
  assert.equal(traderRow.hasPhoto, true);
  assert.equal(workerRow.hasPhoto, false);
  const traderPhotoPath = '/users/' + traderRow.id + '/photo';
  assert.deepEqual(await api(traderPhotoPath, { token: owner, binary: true }), await api(photoPath, { token: trader, binary: true }));
  await api(traderPhotoPath, { status: 401 });
  await api(traderPhotoPath, { token: worker, status: 403 });
  await api(traderPhotoPath, { token: trader, status: 403 });
  await api(traderPhotoPath, { token: other, status: 404 });
  await api('/users/' + workerRow.id + '/photo', { token: owner, status: 404 });
  await api(traderPhotoPath, { token: owner, method: 'DELETE', status: 404 });
  await api(photoPath, { token: owner, method: 'DELETE', status: 204 });
  await api(photoPath, { token: owner, method: 'DELETE', status: 204 });
  await api(photoPath, { token: owner, status: 404 });
  assert.equal((await api(path, { token: trader })).hasPhoto, true);
  await api(photoPath, { token: trader, method: 'DELETE', status: 204 });
  console.log('PASS Office profile name, role preservation, owner and trader photos, upload validation, replay and account isolation.');
}

async function checkWorkerSessionWeek(api, fixture, pool) {
  const login = phone => api('/auth/login', { json: { phone, password: fixture.password }, status: 201 });
  const [worker, owner] = await Promise.all([login('0003'), login('0001')]);
  const readSession = async id => (await pool.query(
    'SELECT created_at, expires_at FROM auth_sessions WHERE id = $1', [id],
  )).rows[0];
  const week = 7 * 24 * 60 * 60 * 1000;
  const workerRow = await readSession(worker.sessionId);
  assert.ok(Math.abs(workerRow.expires_at - workerRow.created_at - week) < 1000);
  assert.equal(worker.sessionExpiresAt, workerRow.expires_at.toISOString());
  const ownerRow = await readSession(owner.sessionId);
  assert.ok(Math.abs(ownerRow.expires_at - ownerRow.created_at - 30 * 24 * 60 * 60 * 1000) < 1000);
  const refreshed = await api('/auth/refresh', { json: { refreshToken: worker.refreshToken }, status: 201 });
  assert.equal(refreshed.sessionExpiresAt, worker.sessionExpiresAt);
  assert.notEqual(refreshed.refreshToken, worker.refreshToken);
  await pool.query("UPDATE auth_sessions SET created_at = now() - interval '8 days', expires_at = now() + interval '22 days' WHERE id = $1", [worker.sessionId]);
  const migration = await readFile(join(__dirname, '../../server/db/migrations/0049_worker_session_week.sql'), 'utf8');
  await pool.query(migration);
  const legacy = await readSession(worker.sessionId);
  assert.equal(legacy.expires_at - legacy.created_at, week);
  assert.equal((await readSession(owner.sessionId)).expires_at.toISOString(), ownerRow.expires_at.toISOString());
  await api('/auth/refresh', { json: { refreshToken: refreshed.refreshToken }, status: 401 });
  await api('/auth/sessions', { token: refreshed.accessToken, status: 401 });
  await api('/auth/sessions', { token: owner.accessToken });
  console.log('PASS seven-day worker session: expiry, non-extending refresh, legacy cap, bearer and refresh rejection, owner policy.');
}

async function checkWorkerProductPhotos(api, fixture, enableReceiptReview) {
  const { warehouse, unassigned, supplier, customer, product, password } = fixture;
  const login = async phone => (await api('/auth/login', { json: { phone, password }, status: 201 })).accessToken;
  const [owner, trader, worker, other] = await Promise.all(['0001', '0002', '0003', '0004'].map(login));
  const scope = '?warehouseId=' + warehouse;
  const bytes = await catalogPhoto();
  const form = new FormData();
  form.set('photo', new Blob([bytes], { type: 'image/png' }), 'product.png');
  const { photoUrl } = await api('/products/' + product, { token: owner, method: 'PATCH', form });
  const image = '/stock/product-photos/' + photoUrl.split('/').at(-1);
  const order = await api('/orders', { token: trader, status: 201, json: {
    warehouseId: warehouse, supplierId: supplier, customerId: customer,
    lines: [{ productId: product, brand: 'PHOTO-FIXTURE', cartons: 4, qtyPerCarton: 10 }],
  } });
  await api(image + scope, { token: worker, status: 404 });
  assert.deepEqual(await api(image + scope + '&catalog=true', { token: worker, binary: true }), bytes);
  await api(image + scope + '&catalog=true', { token: other, status: 403 });
  await api(image + '?warehouseId=' + unassigned + '&catalog=true', { token: worker, status: 403 });
  await api(image + scope + '&catalog=false', { token: worker, status: 400 });
  await api('/orders/' + order.id + '/confirm', { token: trader, method: 'POST' });
  assert.deepEqual(await api(image + scope, { token: worker, binary: true }), bytes);
  await api(image + scope, { status: 401 });
  await api(image + scope, { token: other, status: 403 });
  await api(image + '?warehouseId=' + unassigned, { token: worker, status: 403 });
  await api(photoUrl.slice('/api/v1'.length), { token: worker, status: 403 });
  const queue = await api('/orders/awaiting' + scope, { token: worker });
  assert.equal(queue.find(row => row.id === order.id).lines[0].product.photoUrl, photoUrl);
  const receive = () => api('/receipts/confirm', { token: worker, json: {
    clientOperationId: randomUUID(), warehouseId: warehouse, orderId: order.id,
    lines: [{ orderLineId: order.lines[0].id, cartons: 1, unitsPerCarton: 10, condition: 'ok' }],
  } });
  await receive();
  const balance = (await api('/stock' + scope, { token: worker })).balances.find(row => row.productId === product);
  assert.equal(balance.product.photoUrl, photoUrl);
  const movement = (await api('/stock/movements' + scope, { token: worker })).movements.find(row => row.productId === product);
  assert.equal(movement.product.photoUrl, photoUrl);
  const dispatch = await api('/dispatches', { token: worker, status: 201, json: {
    warehouseId: warehouse, customerId: customer, clientOperationId: randomUUID(),
    lines: [{ supplierId: supplier, productId: product, brand: 'PHOTO-FIXTURE', cartons: 1 }],
  } });
  assert.equal(dispatch.lines[0].product.photoUrl, photoUrl);
  assert.equal(dispatch.lines[0].product.sku, undefined);
  await enableReceiptReview();
  const held = await receive();
  const review = await api('/warehouses/' + warehouse + '/receipt-reviews/' + held.reviewId, { token: worker });
  assert.equal(review.products.find(row => row.id === product).photoUrl, photoUrl);
  console.log('PASS worker catalog photos: private bytes, draft/warehouse/tenant/auth boundaries, queue, stock, activity, dispatch and held review.');
}

async function runWorkflows(origin, fixture, clients, hooks) {
  const api = makeApi(origin);
  const { warehouse, unassigned, supplier, customer, product, password } = fixture;
  const auth = phone => api('/auth/login', { json: { phone, password }, status: 201 });
  const login = async phone => (await auth(phone)).accessToken;
  const [owner, trader, worker, other] = await Promise.all(['0001', '0002', '0003', '0004'].map(login));
  const scope = '?warehouseId=' + warehouse;


  await checkOfficeProfiles(api, { owner, trader, worker, other });
  await checkCatalogPhotos(api, { owner, trader, worker, other, warehouse, unassigned });
  await checkTrash(api, { owner, trader, other, trash: hooks.trash });
  await checkCatalogFields(api, { owner, trader, worker, other }, fixture);
  await checkPartyPhotos(api, { owner, trader, worker, other, trash: hooks.trash });

  assert.equal((await api('/health/ready')).database, 'up');
  await api('/settings/receiving-tolerances', { token: owner });
  await api('/settings/receiving-tolerances', { token: trader, status: 403 });
  await api('/imports?warehouseId=' + unassigned, { token: trader, status: 403 });
  await api('/exports' + scope, { token: worker, status: 403 });
  await api('/imports' + scope, { token: worker, status: 403 });

  async function importInvoice(kind, token, bytes = source, type = 'image/png', filename = 'synthetic.png',
    provider = type === xlsxType ? 'xlsx' : 'sample') {
    const form = new FormData();
    form.set('uploadId', randomUUID());
    form.set('purpose', kind === 'orders' ? 'invoice_source' : 'expense_invoice');
    form.set('file', new Blob([bytes], { type }), filename);
    const file = await api('/files' + scope, { token, form, status: 201 });
    const filepath = '/files/' + file.id + '/content';
    assert.deepEqual(await api(filepath, { token, binary: true }), bytes);
    await api(filepath, { status: 401 });
    await api(filepath, { token: worker, status: 403 });
    await api(filepath, { token: other, status: 404 });
    const job = await api('/' + kind + '/extract', { token, json: { warehouseId: warehouse, fileId: file.id }, status: 201 });
    const path = '/imports/' + job.id;
    await api(path, { token: other, status: 404 });
    const draft = await poll(() => api(path, { token }), value => ['draft', 'failed'].includes(value.status), kind + ' extraction');
    assert.equal(draft.status, provider === null ? 'failed' : 'draft', draft.error ?? undefined);
    if (provider !== null) assert.equal(draft.provider, provider);
    if (provider === 'sample') {
      assert.ok(draft.unreviewedFields.length);
      await api(path + '/commit', { token, method: 'POST', status: 409 });
    }
    return { path, draft, file };
  }

  await require('./invoice-pdf-checks.cjs').checkInvoicePdf(api, fixture, trader, importInvoice, server('puppeteer-core').launch);

  const purchase = await importInvoice('orders', trader);
  const reviewedPurchase = await api(purchase.path, { token: trader, method: 'PATCH', json: {
    lines: purchase.draft.draft.lines.map(() => ({ productId: product })),
    review: { supplierId: supplier, customerId: customer, reviewedFields: purchase.draft.unreviewedFields },
  } });
  assert.deepEqual(reviewedPurchase.reconciliation.issues.map(issue => issue.code), ['missing_deposit', 'missing_delivery_date']);
  const unacknowledged = await api(purchase.path + '/commit', { token: trader, method: 'POST', status: 409 });
  assert.equal(unacknowledged.code, 'INVOICE_RECONCILIATION_REQUIRED');
  await api(purchase.path, { token: trader, method: 'PATCH', json: { review: {
    reconciliationKey: reviewedPurchase.reconciliation.reviewKey,
  } } });
  const commit = () => api(purchase.path + '/commit', { token: trader, method: 'POST', status: 201 });
  const { orderId } = await commit();
  assert.equal((await commit()).orderId, orderId);
  const orderPath = '/orders/' + orderId;
  const order = await api(orderPath, { token: trader });
  assert.equal(order.status, 'draft');
  assert.equal(order.totalAmount, 2880);
  await api(orderPath + '/confirm', { token: trader, method: 'POST' });

  const originalBook = new Workbook();
  const originalSheet = originalBook.addWorksheet('Invoice');
  originalSheet.addRows([
    ['供应商', 'Sample supplier'], ['币种', 'USD'],
    ['产品', '箱数', '每箱', '单价', '金额'],
    ['测试商品', 2, 4, 1.5, 12],
  ]);
  const original = Buffer.from(await originalBook.xlsx.writeBuffer());
  const spreadsheet = await importInvoice('orders', trader, original, xlsxType, 'synthetic.xlsx');
  assert.equal(spreadsheet.draft.draft.header.supplierName.value, 'Sample supplier');
  assert.equal(spreadsheet.draft.draft.lines[0].amount.value, 12);

  const reconcileBook = new Workbook();
  reconcileBook.addWorksheet('Invoice').addRows([
    ['Order date', '2026-01-10', 'Currency', 'CNY'],
    ['Delivery date', new Date('2026-01-20T00:00:00.000Z'), 'Deposit date', '2026年10月20日'],
    ['Product', 'Cartons', 'Units per carton', 'Unit price', 'Amount'],
    ['Synthetic order line', 10, 40, 16.98, 6792],
    ['Total', null, null, null, 6792],
    ['Deposit', null, null, null, 2000],
    ['Freight', null, null, null, 150],
    ['Balance due', null, null, null, 4942],
  ]);
  const reconciliationImport = await importInvoice('orders', trader, Buffer.from(await reconcileBook.xlsx.writeBuffer()), xlsxType, 'reconciliation.xlsx');
  const reconciliationPath = reconciliationImport.path;
  const previewReconciliation = (json = {}, token = trader, status = 200) =>
    api(reconciliationPath + '/reconciliation', { token, method: 'POST', json, status });
  const initialReconciliation = await previewReconciliation();
  assert.equal(initialReconciliation.source.totalAmount, 6792);
  assert.equal(initialReconciliation.source.expectedDate, '2026-01-20');
  assert.equal(initialReconciliation.source.depositDate, '2026-10-20');
  assert.deepEqual(initialReconciliation.calculated, {
    totalAmount: '6792.00', deposit: '2000.00', freight: '150.00', balance: '4942.00', lineAmounts: ['6792.00'],
  });
  assert.deepEqual(initialReconciliation.issues.map(issue => issue.code), ['delivery_before_deposit']);
  await previewReconciliation({}, worker, 403);
  await previewReconciliation({}, other, 404);
  const disputed = await previewReconciliation({ header: { expectedDate: '2026-01-01', freight: 151 }, lines: [{ unitPrice: '17.0000' }] });
  assert.deepEqual(disputed.issues.map(issue => issue.code),
    ['delivery_before_order', 'delivery_before_deposit', 'freight_mismatch', 'line_total_mismatch', 'invoice_total_mismatch', 'balance_mismatch']);
  assert.equal(disputed.calculated.balance, '4951.00');
  assert.notEqual(disputed.reviewKey, initialReconciliation.reviewKey);
  assert.equal((await previewReconciliation()).calculated.totalAmount, '6792.00');
  const invalid = await previewReconciliation({ header: { expectedDate: '2026-02-30', freight: -1 } });
  assert.deepEqual(invalid.issues.filter(issue => issue.blocking).map(issue => issue.code), ['invalid_freight', 'invalid_delivery_date']);
  const offset = await previewReconciliation({ header: { deposit: 2050, freight: 200, expectedDate: '2026-10-21' } });
  assert.equal(offset.calculated.balance, '4942.00');
  assert.deepEqual(offset.issues.map(issue => issue.code), ['deposit_mismatch', 'freight_mismatch']);
  const rounded = await previewReconciliation({ lines: [{ cartons: 1, qtyPerCarton: 1, unitPrice: '1.0050' }] });
  assert.deepEqual(rounded.calculated.lineAmounts, ['1.01']);
  assert.ok(rounded.issues.some(issue => issue.code === 'deposit_exceeds_payable'));
  await api(reconciliationPath, { token: trader, method: 'PATCH', json: {
    header: { freight: 151 },
    lines: [{ productId: product }],
    review: { supplierId: supplier, customerId: customer, reconciliationKey: initialReconciliation.reviewKey },
  } });
  await api(reconciliationPath + '/commit', { token: trader, method: 'POST', status: 409 });
  const correctedInvoice = await api(reconciliationPath, { token: trader, method: 'PATCH', json: {
    header: { freight: 150, expectedDate: '2026-10-21' },
  } });
  assert.equal(correctedInvoice.reconciliation.source.freight, 150);
  assert.equal(correctedInvoice.reconciliation.source.expectedDate, '2026-01-20');
  assert.deepEqual(correctedInvoice.reconciliation.issues, []);
  const reconciledCommit = await api(reconciliationPath + '/commit', { token: trader, method: 'POST', status: 201 });
  const reconciledOrder = await api('/orders/' + reconciledCommit.orderId, { token: trader });
  assert.deepEqual([reconciledOrder.totalAmount, reconciledOrder.deposit, reconciledOrder.expectedDate], [6792, 2000, '2026-10-21']);
  console.log('PASS invoice reconciliation: source values, exact totals and balance, missing and conflicting dates, review keys, order persistence and preview access.');

  async function importQuantities(columns, rows, name) {
    const book = new Workbook();
    book.addWorksheet('Quantities').addRows([['Currency', 'USD'], columns, ...rows]);
    return importInvoice('orders', trader, Buffer.from(await book.xlsx.writeBuffer()), xlsxType, name);
  }
  const inferred = await importQuantities(
    ['Product', 'Quantity (pcs)', 'Weight per carton', 'Qty per carton', 'Unit price', 'Amount'],
    [['Exact packing', 400, 20, 40, 2, 800]], 'inferred-cartons.xlsx');
  const [inferredLine] = inferred.draft.draft.lines;
  assert.deepEqual([inferredLine.sourceTotalUnits.value, inferredLine.cartons.value, inferredLine.qtyPerCarton.value], [400, 10, 40]);
  assert.equal(inferredLine.cartons.source, 'xlsx_inferred');
  assert.deepEqual(inferred.draft.unreviewedFields, ['lines[0].cartons']);
  const confirmInferred = reviewedFields => api(inferred.path, { token: trader, method: 'PATCH', json: {
    lines: [{ productId: product }], review: { supplierId: supplier, customerId: customer, reviewedFields },
  } });
  await confirmInferred([]);
  await api(inferred.path + '/commit', { token: trader, method: 'POST', status: 409 });
  const reviewedInference = await confirmInferred(inferred.draft.unreviewedFields);
  await api(inferred.path, { token: trader, method: 'PATCH', json: { review: {
    reconciliationKey: reviewedInference.reconciliation.reviewKey,
  } } });
  const inferredOrder = await api(inferred.path + '/commit', { token: trader, method: 'POST', status: 201 });
  const [inferredOrderLine] = (await api('/orders/' + inferredOrder.orderId, { token: trader })).lines;
  assert.deepEqual([inferredOrderLine.cartons, inferredOrderLine.qty, inferredOrderLine.amount], [10, 400, 800]);

  const uncertain = await importQuantities(
    ['الكمية / كرتون', 'إجمالي القطع', 'المنتج', 'عدد الكراتين'],
    [[40, 401, 'Non-divisible packing'], [40, 400, 'Conflicting count', 40],
      [null, 400, 'Missing pack count'], [40, 400, 'Explicit count', 10],
      [40, 400, 'Malformed explicit count', '10+1']], 'verify-cartons.xlsx');
  assert.deepEqual(uncertain.draft.draft.lines.map(line => [line.cartons.value, line.sourceTotalUnits.value]),
    [[null, 401], [40, 400], [null, 400], [10, 400], [null, 400]]);
  assert.deepEqual(uncertain.draft.unreviewedFields, [
    'lines[0].cartons', 'lines[1].cartons', 'lines[2].cartons', 'lines[2].qtyPerCarton', 'lines[4].cartons',
  ]);
  console.log('PASS XLSX carton inference, source pieces, distinct Arabic and English columns, exact review gate, and ambiguous counts.');

  const expense = await importInvoice('expenses', owner);
  const categories = await api('/expense-categories', { token: owner });
  const categoryId = categories.categories.find(category => category.active).id;
  await api(expense.path, { token: owner, method: 'PATCH', json: {
    review: { categoryId, customerId: customer, reviewedFields: expense.draft.unreviewedFields },
  } });
  const { expenseId } = await api(expense.path + '/commit', { token: owner, method: 'POST', status: 201 });
  assert.equal((await api('/expenses/' + expenseId, { token: trader })).invoiceFileId, expense.file.id);

  async function workbook(kind, filters) {
    const job = await api('/exports', { token: trader, json: { warehouseId: warehouse, kind, filters }, status: 201 });
    const path = '/exports/' + job.id;
    await poll(() => api(path, { token: trader }), value => value.status === 'completed', kind + ' workbook');
    await api(path + '/file', { token: worker, status: 403 });
    await api(path + '/file', { token: other, status: 404 });
    const book = new Workbook();
    await book.xlsx.load(await api(path + '/file', { token: trader, binary: true }));
    return book.getWorksheet(1);
  }

  const photo = new FormData();
  const catalogImage = await catalogPhoto();
  photo.set('photo', new Blob([catalogImage], { type: 'image/png' }), 'product.png');
  const uploadedProduct = await api('/products/' + product, { token: trader, method: 'PATCH', form: photo });
  const workerPhoto = '/stock/product-photos/' + uploadedProduct.photoUrl.split('/').at(-1);
  assert.deepEqual(await api(workerPhoto + scope, { token: worker, binary: true }), catalogImage);
  await api(workerPhoto + '?warehouseId=' + unassigned, { token: worker, status: 403 });
  const photoQueue = await api('/orders/awaiting' + scope, { token: worker });
  assert.equal(photoQueue.find(order => order.id === orderId).lines.find(line => line.product.id === product).product.photoUrl, uploadedProduct.photoUrl);
  await api('/products/' + product, { token: owner, method: 'DELETE', status: 409 });
  await api('/parties/' + supplier, { token: owner, method: 'DELETE', status: 409 });
  await api('/parties/' + customer, { token: owner, method: 'DELETE', status: 409 });
  const orderSheet = await workbook('purchase_order', { orderId });
  assert.ok(orderSheet.getImages().some(({ imageId }) =>
    Buffer.from(orderSheet.workbook.getImage(imageId).buffer ?? []).equals(catalogImage)));
  await api('/products/' + product, { token: trader, method: 'PATCH', json: { photoUrl: fixture.productPhoto } });
  for (const name of ['Synthetic item', 'منتج تجريبي', '测试商品']) {
    assert.ok(orderSheet.getRow(10).values.includes(name));
  }
  const expenseSheet = await workbook('expenses', { customerId: customer });
  assert.equal(expenseSheet.getCell('D2').value, 100.5);
  assert.equal(expenseSheet.rowCount, 3); // Header, one filtered expense, totals.

  const socket = io(origin, { auth: { token: trader }, transports: ['websocket'], autoConnect: false, reconnection: false });
  clients.push(socket);
  async function connect() {
    const connected = new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error('Socket connection timed out')), 5_000);
      socket.once('connect', () => { clearTimeout(timer); resolve(); });
    });
    socket.connect();
    await connected;
    assert.equal((await socket.timeout(4000).emitWithAck('subscribe', { warehouseId: unassigned })).ok, false);
    assert.deepEqual(await socket.timeout(4000).emitWithAck('subscribe', { warehouseId: warehouse }), { ok: true, warehouseId: warehouse });
  }
  await connect();
  const receive = (cartons) => api('/receipts/confirm', { token: worker, json: {
    clientOperationId: randomUUID(), warehouseId: warehouse, orderId,
    lines: [{ orderLineId: order.lines[0].id, cartons, condition: 'ok' }],
  } });
  const event = new Promise(resolve => socket.once('receipt.confirmed', resolve));
  const receiptForReview = await receive(2);
  assert.ok(await Promise.race([event, delay(5000).then(() => null)]), 'live receipt event');
  socket.disconnect();
  await receive(2);
  await connect();
  assert.equal((await api(orderPath, { token: trader })).status, 'partly_received');
  const balances = await api('/stock' + scope, { token: trader });
  assert.equal(balances.balances.reduce((total, row) => total + Number(row.cartons), 0), 4);

  const [otherWorker, otherTrader] = await Promise.all(['0005', '0006'].map(login));
  const [workerSession, traderSession, otherTraderSession] = await Promise.all(['0003', '0002', '0006'].map(auth));
  const receiptReview = await checkReview(api, {
    warehouse, unassigned, owner, trader: { id: traderSession.user.id, token: trader },
    worker: { id: workerSession.user.id, token: worker }, otherWorker, other,
    otherTrader: { id: otherTraderSession.user.id, token: otherTrader }, receipt: receiptForReview, order,
  });
  await hooks.checkReviewPrivileges(receiptReview.id, workerSession.user);
  assert.deepEqual(await api('/stock' + scope, { token: trader }), balances);
  const legacyComparisonSheet = await workbook('order_vs_received', { orderId });
  const legacyComparison = legacyComparisonSheet.getRows(2, legacyComparisonSheet.rowCount - 2)
    .find(row => row.getCell('D').value === order.lines[0].brand);
  assert.ok(legacyComparison);
  assert.deepEqual(['H', 'I', 'O'].map(column => legacyComparison.getCell(column).value), [4, 96, 0]);
  const legacyReceiptSheet = await workbook('goods_received', {});
  const legacyReceiptRow = legacyReceiptSheet.getRows(2, legacyReceiptSheet.rowCount - 2)
    .find(row => row.getCell('A').value === receiptForReview.receiptNo);
  assert.ok(legacyReceiptRow);
  assert.deepEqual(['H', 'I', 'N', 'O'].map(column => legacyReceiptRow.getCell(column).value), [2, 48, 'Posted', null]);

  const noteForm = (id, filename = 'synthetic-delivery.png') => {
    const form = new FormData();
    form.set('uploadId', id);
    form.set('purpose', 'delivery_note');
    form.set('file', new Blob([source], { type: 'image/png' }), filename);
    return form;
  };
  const uploadNote = (id, status = 201) => api('/files' + scope, { token: worker, form: noteForm(id), status });
  const staffSignals = [];
  const collectSignal = signal => staffSignals.push(signal);
  socket.on('staff.inbox', collectSignal);
  const stableUpload = randomUUID();
  const [sent, replay] = await Promise.all([uploadNote(stableUpload), uploadNote(stableUpload)]);
  assert.equal(sent.id, replay.id);
  const myDocumentNotices = async (token, fileId) =>
    (await api('/staff/inbox?limit=100', { token })).items.filter(item => item.kind === 'worker_document' && item.fileId === fileId);
  const [ownerNotice] = await myDocumentNotices(owner, sent.id);
  assert.ok(ownerNotice);
  assert.equal((await myDocumentNotices(owner, sent.id)).length, 1);
  const traderNotices = await myDocumentNotices(trader, sent.id);
  assert.equal(traderNotices.length, 1);
  await poll(async () => staffSignals, signals => signals.some(signal => signal.notificationId === traderNotices[0].id), 'live invoice notification');
  assert.deepEqual(staffSignals.find(signal => signal.notificationId === traderNotices[0].id), { notificationId: traderNotices[0].id });
  socket.off('staff.inbox', collectSignal);
  for (const token of [worker, otherTrader, other]) assert.equal((await myDocumentNotices(token, sent.id)).length, 0);
  await api('/staff/inbox/' + ownerNotice.id, { token: trader, status: 404 });
  const countsPath = '/imports/counts' + scope;
  const beforeOpen = await api(countsPath, { token: owner });
  await api('/staff/inbox/' + ownerNotice.id + '/open', { method: 'PATCH', token: owner });
  assert.equal((await api(countsPath, { token: owner })).unopened, beforeOpen.unopened - 1);
  await api(countsPath, { token: otherTrader, status: 403 });
  const notePath = '/delivery-notes/' + sent.id;
  const filePath = '/files/' + sent.id + '/content';
  assert.deepEqual(await api(filePath, { token: worker, binary: true }), source);
  assert.deepEqual(await api(filePath, { token: trader, binary: true }), source);
  for (const token of [otherWorker, otherTrader, other]) {
    await api(notePath, { token, status: 404 });
    await api(notePath + '/extract', { token, method: 'POST', status: 404 });
  }
  await api(filePath, { token: otherWorker, status: 404 });
  assert.deepEqual((await api('/files' + scope + '&purpose=delivery_note', { token: otherWorker })).files, []);
  assert.deepEqual((await api('/delivery-notes' + scope, { token: otherWorker })).deliveryNotes, []);
  await api('/delivery-notes' + scope, { token: otherTrader, status: 403 });
  await api(notePath + '/retake', { token: worker, method: 'POST', status: 403 });

  const note = await api(notePath, { token: trader });
  assert.ok(note.importId, 'worker upload should enqueue extraction automatically');
  assert.equal((await api('/imports' + scope, { token: trader })).imports.filter(item => item.sourceFileId === sent.id).length, 1);
  const noteReviewPath = '/imports/' + note.importId;
  await api(noteReviewPath, { token: worker, status: 403 });
  const review = await poll(() => api(noteReviewPath, { token: trader }), value => value.status === 'draft', 'delivery-note extraction');
  assert.equal(review.sourceType, 'delivery_note');
  assert.equal(review.provider, 'sample');
  assert.equal(review.draft.lines[0].cartons.value, 3);
  assert.equal(review.draft.lines[0].unitPrice.value, null);
  assert.equal(review.draft.header.totalAmount.value, null);
  const workerStatus = () => api(notePath, { token: worker });
  assert.deepEqual(Object.keys(await workerStatus()).sort(), ['createdAt', 'fileId', 'order', 'status', 'warehouseId']);
  assert.equal((await workerStatus()).status, 'waiting_for_review');
  assert.equal((await workerStatus()).order, null);
  await api(noteReviewPath + '/commit', { token: trader, method: 'POST', status: 409 });
  const reviewed = await api(noteReviewPath, { token: trader, method: 'PATCH', json: {
    header: { currency: 'USD', totalAmount: '99.00' },
    lines: [{ productId: product, unitPrice: '33.00', amount: '99.00' }],
    review: { supplierId: supplier, customerId: customer, reviewedFields: review.unreviewedFields },
  } });
  assert.equal(reviewed.draft.header.currency.value, null);
  assert.equal(reviewed.draft.lines[0].unitPrice.value, null);
  await api(noteReviewPath, { method: 'DELETE', token: trader, status: 403 });
  await api(noteReviewPath, { method: 'DELETE', token: other, status: 404 });
  const beforeDelete = await api(countsPath, { token: owner });
  await api(noteReviewPath, { method: 'DELETE', token: owner, status: 204 });
  assert.equal((await api(countsPath, { token: owner })).draft, beforeDelete.draft - 1);
  await api(noteReviewPath, { token: owner, status: 404 });
  assert.equal((await workerStatus()).status, 'cancelled');
  assert.equal((await uploadNote(stableUpload)).id, sent.id);
  assert.equal((await workerStatus()).status, 'cancelled');
  const trashed = (await api('/trash', { token: owner })).items.find(item => item.kind === 'invoice_import');
  assert.ok(trashed);
  await api('/trash/' + trashed.id + '/restore', { method: 'POST', token: owner, status: 201 });
  assert.equal((await api(notePath, { token: trader })).importId, note.importId);
  assert.deepEqual((await api(noteReviewPath, { token: trader })).draft, reviewed.draft);
  assert.equal((await myDocumentNotices(trader, sent.id)).length, 1);
  const commitNote = () => api(noteReviewPath + '/commit', { token: trader, method: 'POST', status: 201 });
  const [createdNoteOrder, sameNoteOrder] = await Promise.all([commitNote(), commitNote()]);
  await api(noteReviewPath, { method: 'DELETE', token: owner, status: 409 });
  const receivedOrder = createdNoteOrder.orderId;
  assert.equal(receivedOrder, sameNoteOrder.orderId);
  assert.equal((await workerStatus()).order, null);
  const awaiting = () => api('/orders/awaiting' + scope, { token: worker });
  assert.ok(!(await awaiting()).some(row => row.id === receivedOrder));
  const confirmed = await api('/orders/' + receivedOrder + '/confirm', { token: trader, method: 'POST' });
  assert.deepEqual((await workerStatus()).order, { id: receivedOrder, orderNo: confirmed.orderNo });
  assert.equal((await workerStatus()).status, 'order_ready');
  const queuedOrder = (await awaiting()).find(row => row.id === receivedOrder);
  assert.ok(queuedOrder);
  await hooks.enableReceiptReview();
  const receiptPayload = { clientOperationId: randomUUID(), warehouseId: warehouse, orderId: receivedOrder,
    lines: [{ orderLineId: queuedOrder.lines[0].id, cartons: 3, condition: 'ok' }] };
  const receipt = await api('/receipts/confirm', { token: worker, json: receiptPayload });
  assert.equal((await api('/receipts/confirm', { token: worker, json: receiptPayload })).id, receipt.id);
  assert.equal(receipt.stockState, 'held');
  assert.equal(receipt.stockMovements.length, 0);
  const noteReceiptReview = '/warehouses/' + warehouse + '/receipt-reviews/' + receipt.reviewId;
  let noteReviewRevision = 1;
  for (const issue of (await api(noteReceiptReview, { token: owner })).issues) {
    const resolved = await api(noteReceiptReview + '/resolve', { token: owner, json: {
      clientOperationId: randomUUID(), expectedRevision: noteReviewRevision, issueId: issue.id, note: 'Checked the received quantities.',
    } });
    noteReviewRevision = resolved.revision;
  }
  await api(noteReceiptReview + '/approve', { token: owner, json: {
    clientOperationId: randomUUID(), expectedRevision: noteReviewRevision, approval: approvalDetails(),
  } });
  assert.equal((await api('/receipts/' + receipt.id, { token: worker })).stockMovements.length, 1);
  assert.equal((await workerStatus()).status, 'received');
  assert.equal((await workerStatus()).order, null);

  const invoiceUploadId = randomUUID();
  const attachInvoice = () => {
    const form = new FormData();
    form.set('uploadId', invoiceUploadId);
    form.set('purpose', 'supplier_invoice');
    form.set('entityType', 'receipt');
    form.set('entityId', receipt.id);
    form.set('file', new Blob([source], { type: 'image/png' }), 'supplier-invoice.png');
    return api('/files' + scope, { token: worker, form, status: 201 });
  };
  const [invoice, invoiceReplay] = await Promise.all([attachInvoice(), attachInvoice()]);
  assert.equal(invoice.id, invoiceReplay.id);
  assert.equal((await myDocumentNotices(trader, invoice.id)).length, 1);
  assert.equal((await myDocumentNotices(otherTrader, invoice.id)).length, 0);
  assert.equal((await api('/imports' + scope, { token: owner })).imports.filter(item => item.sourceFileId === invoice.id).length, 0);
  console.log('PASS invoice intake: both worker upload types, exact replay, recipient isolation, counts, draft edits, owner Trash, restore and committed protection.');
  hooks.pauseNextDeliveryEnqueue();
  const legacyUpload = randomUUID();
  await uploadNote(legacyUpload, 503);
  const legacyFiles = await api('/files' + scope + '&purpose=delivery_note', { token: worker });
  const legacy = legacyFiles.files.find(file => file.uploadId === legacyUpload);
  assert.ok(legacy, 'file survives a failed delivery-note enqueue');
  const legacyPath = '/delivery-notes/' + legacy.id;
  assert.equal((await api(legacyPath, { token: worker })).status, 'uploaded');
  const restarted = await api(legacyPath + '/extract', { token: trader, method: 'POST', status: 201 });
  assert.equal((await uploadNote(legacyUpload)).id, legacy.id);
  assert.equal((await api(legacyPath, { token: trader })).importId, restarted.importId);
  await poll(() => api(legacyPath, { token: trader }), value => value.status === 'waiting_for_review', 'legacy delivery-note extraction');

  hooks.setDeliveryExtractionFailure(true);
  const rejected = await uploadNote(randomUUID());
  const rejectedPath = '/delivery-notes/' + rejected.id;
  const failed = await poll(async () => ({ note: await api(rejectedPath, { token: trader }) }),
    result => result.note.status === 'failed', 'delivery-note failed extraction');
  hooks.setDeliveryExtractionFailure(false);
  await api(rejectedPath + '/extract', { token: worker, method: 'POST', status: 201 });
  const retried = await poll(() => api(rejectedPath, { token: trader }),
    value => value.status === 'waiting_for_review', 'delivery-note retry');
  assert.equal(retried.importId, failed.note.importId);
  assert.equal((await api(rejectedPath + '/retake', { token: trader, method: 'POST', status: 201 })).status, 'retake_requested');
  assert.equal((await api(rejectedPath, { token: worker })).status, 'retake_requested');
  await api('/imports/' + retried.importId + '/commit', { token: trader, method: 'POST', status: 400 });
  await api('/imports/' + retried.importId, { token: owner, method: 'DELETE', status: 204 });
  const discarded = (await api('/trash', { token: owner })).items.find(item => item.kind === 'invoice_import');
  const discardPath = '/trash/' + discarded.id;
  await api('/users', { token: owner, status: 201, json: { name: 'Other warehouse owner', phone: '0099',
    warehouseIds: [unassigned], initialPassword: password, role: 'owner' } });
  const scopedOwner = await login('0099');
  await api(discardPath, { method: 'DELETE', token: scopedOwner, status: 404 });
  await api(discardPath, { method: 'DELETE', token: owner, status: 204 });
  assert.deepEqual(await api('/files/' + rejected.id + '/content', { token: owner, binary: true }), source);
  await api('/trash/' + discarded.id + '/restore', { method: 'POST', token: owner, status: 404 });
  assert.equal((await api(rejectedPath + '/extract', { token: trader, method: 'POST', status: 201 })).status, 'cancelled');
  assert.equal((await api(rejectedPath, { token: owner })).importId, null);

  await checkHeldReceiving(api, {
    ...fixture, owner, trader, worker, otherWorker, image: source, workerId: workerSession.user.id,
  }, socket, hooks.checkReleaseLedger, workbook);
  const evidence = await checkReceivingDiscrepancies(api, {
    ...fixture, owner, trader, traderId: traderSession.user.id, worker, otherWorker, otherTrader, other, image: source,
  }, hooks.failNextStorageWrite);
  await checkApprovalAccountability(api, {
    ...fixture, owner, trader, worker, other, otherTrader, image: source,
    ownerId: (await auth('0001')).user.id, traderId: traderSession.user.id, workerUser: workerSession.user,
  }, hooks.accountability);
  await checkStaffNotifications(api, {
    ...fixture, owner, trader, worker, other, reviewOwnerId: (await auth('0001')).user.id,
  }, hooks.staff);
  const approvalPhoto = await catalogPhoto('png', 41, 31);
  const approvalUpload = new FormData();
  approvalUpload.set('photo', new Blob([approvalPhoto], { type: 'image/png' }), 'approval.png');
  const approvalProduct = await api('/products/' + product, { token: owner, method: 'PATCH', form: approvalUpload });
  await checkReceiptDocuments(api, { ...fixture, owner, trader, worker, other, otherTrader }, Workbook, hooks.documents);
  await api('/products/' + product, { token: owner, method: 'PATCH', json: { photoUrl: fixture.productPhoto } });
  await hooks.trash.expirePhoto(approvalProduct.tenantId, approvalProduct.photoUrl);
  await hooks.trash.purge();
  assert.deepEqual(await api(approvalProduct.photoUrl.slice('/api/v1'.length), { token: owner, binary: true }), approvalPhoto);
  await checkWhatsApp(api, { ...fixture, owner, trader, worker, other, otherTrader }, hooks.whatsapp);
  const receivedSheet = await workbook('goods_received', { from: '2026-12-04', to: '2026-12-04' });
  const receiptRow = receivedSheet.getRows(2, receivedSheet.rowCount - 1)
    .find(row => row.getCell(1).value === evidence.receiptNo);
  assert.equal(receiptRow?.getCell(13).value, '/api/v1/files/' + evidence.goodsPhotoId + '/content');


}

async function seedHistoricalReceipt(pool, fixture, withReview, withApproval) {
  const tenant = (await pool.query('SELECT tenant_id FROM warehouses WHERE id = $1', [fixture.unassigned])).rows[0].tenant_id;
  const owner = (await pool.query("SELECT id FROM users WHERE tenant_id = $1 AND phone = '0006'", [tenant])).rows[0].id;
  const orderId = randomUUID(), orderLineId = randomUUID(), receiptId = randomUUID(), receiptLineId = randomUUID();
  await pool.query(`INSERT INTO orders (id, tenant_id, warehouse_id, order_no, customer_id, supplier_id, status)
    VALUES ($1, $2, $3, 'LEGACY-PO', $4, $5, 'received')`, [orderId, tenant, fixture.unassigned, fixture.customer, fixture.supplier]);
  await pool.query(`INSERT INTO order_lines (id, tenant_id, order_id, product_id, cartons, qty_per_carton, qty)
    VALUES ($1, $2, $3, $4, 2, 3, 6)`, [orderLineId, tenant, orderId, fixture.product]);
  await pool.query(`INSERT INTO receipts (id, tenant_id, warehouse_id, receipt_no, order_id, received_by)
    VALUES ($1, $2, $3, 'LEGACY-RCPT', $4, $5)`, [receiptId, tenant, fixture.unassigned, orderId, owner]);
  await pool.query(`INSERT INTO receipt_lines (id, tenant_id, receipt_id, order_line_id, product_id, cartons, qty)
    VALUES ($1, $2, $3, $4, $5, 2, 6)`, [receiptLineId, tenant, receiptId, orderLineId, fixture.product]);
  await pool.query(`INSERT INTO stock_movements (tenant_id, warehouse_id, product_id, cartons, qty, kind, ref_id, receipt_line_id)
    VALUES ($1, $2, $3, 2, 6, 'receipt', $4, $5)`, [tenant, fixture.unassigned, fixture.product, receiptId, receiptLineId]);
  await pool.query(`INSERT INTO client_operations (tenant_id, operation_id, user_id, warehouse_id, kind, receipt_id, request_hash, response)
    VALUES ($1, $2, $3, $4, 'receipt.confirm', $5, 'historical-ack', $6)`,
    [tenant, randomUUID(), owner, fixture.unassigned, receiptId, JSON.stringify({ id: receiptId, status: 'confirmed' })]);
  if (withReview) {
    const { rows: [review] } = await pool.query(`INSERT INTO receipt_reviews
      (tenant_id, warehouse_id, receipt_id, order_id, worker_id, arrived_at, submitted_at, expected_lines)
      VALUES ($1, $2, $3, $4, $5, now(), now(), '[]') RETURNING id`, [tenant, fixture.unassigned, receiptId, orderId, owner]);
    if (withApproval) {
      await pool.query(`INSERT INTO receipt_review_revisions (review_id,revision,actor_id,actual_lines)
        VALUES ($1,1,$2,'[]')`, [review.id, owner]);
      await pool.query("UPDATE receipt_reviews SET status='approved',approved_at=now(),approved_by=$2 WHERE id=$1", [review.id, owner]);
      await pool.query("UPDATE receipts SET released_at=(SELECT approved_at FROM receipt_reviews WHERE id=$2),released_actual_revision=1 WHERE id=$1",
        [receiptId, review.id]);
      await pool.query(`INSERT INTO receipt_approvals (receipt_id,review_id,actual_revision,approver_id,approved_at,snapshot)
        SELECT receipt_id,id,1,approved_by,approved_at,'{"whatsAppNumber":"+12025550199","receiptNo":"LEGACY-RCPT"}'
        FROM receipt_reviews WHERE id=$1`, [review.id]);
    }
  }
}

async function historicalRecords(pool) {
  const movements = await pool.query("SELECT to_jsonb(m) - 'released_weight_kg' AS movement FROM stock_movements m ORDER BY id");
  const operations = await pool.query('SELECT * FROM client_operations ORDER BY id');
  const receipts = await pool.query('SELECT id, status, received_at FROM receipts ORDER BY id');
  return [movements.rows, operations.rows, receipts.rows];
}

async function main() {
  const profile = process.argv[2] ?? 'international';
  assert.ok(['international', 'cn-mainland'].includes(profile), 'Choose international or cn-mainland');
  const previousVersion = {
    '--upgrade-order-expenses': '0060_expense_trash',
    '--upgrade-expense-trash': '0059_expense_owner_actions',
    '--upgrade-expense-actions': '0058_expense_pdf',
    '--upgrade-expense-pdf': '0057_purchase_order_pdf',
    '--upgrade-purchase-order-pdf': '0056_worker_receiving_notifications',
    '--upgrade-worker-notifications': '0055_bulk_customer_deliveries',
    '--upgrade-customer-deliveries': '0050_unexpected_receipt_products',
    '--upgrade-unexpected-products': '0049_worker_session_week',
    '--upgrade-sign-in-protection': '0046_office_attention',
    '--upgrade-office-attention': '0045_hostinger_receipt_email',
    '--upgrade-hostinger-receipt-email': '0044_staff_direct_notifications',
    '--upgrade-direct-notifications': '0043_manual_trash_purge',
    '--upgrade-manual-trash': '0042_managed_user_profile_photos',
    '--upgrade-managed-user-photos': '0041_optional_invitation_phone',
    '--upgrade-invitation-phone': '0040_owner_managed_sign_in',
    '--upgrade-managed-sign-in': '0039_admin_assigned_worker_email',
    '--upgrade-admin-worker-email': '0038_verified_worker_email',
    '--upgrade-worker-email': '0037_document_email',
    '--upgrade-document-email': '0035_owner_mfa',
    '--upgrade-owner-mfa': '0034_staff_invitations',
    '--upgrade-staff-invitations': '0033_office_workspace_preferences',
    '--upgrade-office-workspace': '0032_account_devices_and_activity',
    '--upgrade-office-devices': '0031_office_password_recovery',
    '--upgrade-office-password': '0030_verified_office_email',
    '--upgrade-office-email': '0029_office_profile_photos',
    '--upgrade-office-profile': '0028_expense_category_trash',
    '--upgrade-expense-category-trash': '0027_invoice_intake',
    '--upgrade-invoice-intake': '0026_catalog_party_photos',
    '--upgrade-reviews': '0013_delivery_note_imports',
    '--upgrade-release': '0014_receipt_reviews',
    '--upgrade-evidence': '0015_held_receipt_stock_release',
    '--upgrade-approval': '0016_receiving_discrepancies_supplier_evidence',
    '--upgrade-trash': '0022_catalog_owner_delete',
    '--upgrade-catalog-fields': '0023_system_trash',
    '--upgrade-party-contacts': '0024_catalog_optional_fields',
    '--upgrade-party-photos': '0025_catalog_party_contacts',
    '--upgrade-catalog-delete': '0021_catalog_product_photos',
    '--upgrade-catalog': '0020_receipt_whatsapp_delivery',
    '--upgrade-whatsapp': '0019_customer_receipt_documents',
    '--upgrade-documents': '0018_staff_notifications',
    '--upgrade-staff': '0017_receipt_approval_accountability',
  }[process.argv[3]];
  const upgrade = Boolean(previousVersion);
  const invitationsOnly = process.argv.includes('--staff-invitations-only');
  const documentEmailOnly = process.argv.includes('--document-email-only');
  const orderExpensesOnly = process.argv[3] === '--order-expenses-only-browser';
  const orderExpensesBrowser = process.argv[3] === '--order-expenses-browser';
  const expensePdfBrowser = orderExpensesBrowser || process.argv[3] === '--expense-documents-browser';
  const orderPdfBrowser = orderExpensesOnly || expensePdfBrowser || process.argv[3] === '--purchase-order-documents-browser';
  const hostingerEmailOnly = process.argv.includes('--hostinger-receipt-email-only');
  const managedSignInOnly = process.argv.includes('--managed-sign-in-only') || process.argv.includes('--worker-email-only');
  const mfaOnly = process.argv.includes('--owner-mfa-only');
  const signInProtection = process.argv.includes('--sign-in-protection');
  const unexpectedBrowser = process.argv.includes('--unexpected-products-browser');
  const directDocumentsBrowser = process.argv[3] === '--customer-delivery-documents-browser';
  const directBrowser = directDocumentsBrowser || process.argv[3] === '--customer-delivery-browser';
  const reviewsBrowser = directBrowser || process.argv[3] === '--review-queue-browser' || unexpectedBrowser;
  const deliveryBrowser = process.argv[3] === '--delivery-documents-browser';
  const attentionBrowser = process.argv.includes('--office-attention-browser');
  const reconciliationBrowser = process.argv[3] === '--invoice-reconciliation-browser';
  const settingsBrowser = process.argv[3] === '--settings-expense-browser';
  const mfaBrowser = process.argv[3] === '--owner-mfa-browser';
  const signInBrowser = process.argv[3] === '--sign-in-browser';
  const staffBrowser = process.argv.includes('--staff-inbox-browser');
  const admin = new URL(process.env.TEST_ADMIN_DATABASE_URL ?? '');
  assert.ok(['localhost', '127.0.0.1', '[::1]'].includes(admin.hostname), 'This smoke runner requires local PostgreSQL');
  assert.equal(admin.search, '', 'Use a local PostgreSQL URL without connection overrides');
  const name = 'jahez_pilot_test_' + randomBytes(6).toString('hex');
  const role = name + '_app', secret = randomBytes(24).toString('hex');
  const control = new Client({ connectionString: admin.href });
  const storage = await mkdtemp(join(tmpdir(), 'jahez-pilot-'));
  const clients = [];
  let pool, api, worker, createdRole, createdDatabase;
  try {
    await control.connect();
    await control.query(`CREATE ROLE "${role}" LOGIN PASSWORD '${secret}' NOSUPERUSER NOBYPASSRLS`);
    createdRole = true;
    await control.query(`CREATE DATABASE "${name}"`);
    createdDatabase = true;
    const dbUrl = new URL(admin); dbUrl.pathname = '/' + name;
    pool = new Pool({ connectionString: dbUrl.href });

    const partyPhotosMigration = '0026_catalog_party_photos';
    const partyContactsMigration = '0025_catalog_party_contacts';
    const catalogFieldsMigration = '0024_catalog_optional_fields';
    const trashMigration = '0023_system_trash';
    const deleteMigration = '0022_catalog_owner_delete';
    const catalogMigration = '0021_catalog_product_photos';
    const staffMigration = '0018_staff_notifications';
    const documentMigration = '0019_customer_receipt_documents';
    const whatsappMigration = '0020_receipt_whatsapp_delivery';
    if (upgrade) {
      const staged = join(storage, 'previous');
      const migrations = join(staged, 'db/migrations');
      const platform = join(staged, 'dist/platform');
      await mkdir(migrations, { recursive: true });
      await mkdir(platform, { recursive: true });
      const current = join(__dirname, '../../server');
      await copyFile(join(current, 'dist/platform/migrator.js'), join(platform, 'migrator.js'));
      for (const entry of await readdir(join(current, 'db/migrations'))) {
        if (/^\d{4}_.+\.sql$/.test(entry) && entry.slice(0, -4) <= previousVersion) {
          await copyFile(join(current, 'db/migrations', entry), join(migrations, entry));
        }
      }
      const applied = await require(join(platform, 'migrator.js')).runMigrations(pool, role);
      assert.equal(applied.at(-1), previousVersion);
    } else {
      assert.ok((await runMigrations(pool, role)).includes(partyPhotosMigration));
    }
    await pool.query(`GRANT USAGE ON SCHEMA public TO "${role}";
      GRANT SELECT ON ALL TABLES IN SCHEMA public TO "${role}";
      GRANT INSERT ON users, memberships, auth_sessions, audit_events, parties, products, orders, order_lines, receipts, receipt_lines,
        findings, stock_movements, sync_changes, files, expenses, export_jobs, invoice_imports,
        dispatches, dispatch_lines, dispatch_allocations, stock_adjustments, expense_categories TO "${role}";
      GRANT INSERT, UPDATE ON client_operations, document_counters TO "${role}";
      GRANT UPDATE ON companies, users, parties, products, orders, order_lines, auth_sessions, findings, expense_categories TO "${role}";
      GRANT DELETE ON order_lines TO "${role}";
      GRANT USAGE ON ALL SEQUENCES IN SCHEMA public TO "${role}"`);
    const fixture = await seed(pool, reviewsBrowser || orderPdfBrowser || staffBrowser || deliveryBrowser || attentionBrowser || reconciliationBrowser || settingsBrowser || mfaBrowser || signInBrowser
      ? '11111111-1111-4111-8111-111111111111' : undefined);
    if (upgrade) {
      const previousPhoto = previousVersion === '0041_optional_invitation_phone' ? await catalogPhoto() : undefined;
      if (previousPhoto) {
        await pool.query(`INSERT INTO office_profile_photos (tenant_id, user_id, extension, image_bytes)
          SELECT tenant_id, id, 'png', $1 FROM users WHERE phone = '0006'`, [previousPhoto]);
      }
      if (previousVersion === '0040_owner_managed_sign_in') {
        const token = randomBytes(32).toString('base64url');
        const email = 'legacy-pending-invitation@example.test';
        const phone = '+12025550179';
        fixture.legacyInvitation = { token, email, phone };
        await pool.query(
          `INSERT INTO staff_invitations
           (tenant_id, invited_by, operation_id, email, phone, role, warehouse_ids, token_digest, expires_at, delivery)
           SELECT tenant_id, id, $1, $2, $3, 'trader', ARRAY[$4::uuid], $5, now() + interval '1 day', 'sent'
           FROM users WHERE phone = '0001'`,
          [randomUUID(), email, phone, fixture.warehouse, createHash('sha256').update(token).digest()],
        );
      }
      if (previousVersion === '0039_admin_assigned_worker_email') {
        const staged = 'legacy-office-staged@example.test';
        const verified = 'legacy-office-verified@example.test';
        const conflict = 'legacy-worker-conflict@example.test';
        fixture.legacyOfficeEmails = { staged, verified, conflict };
        await pool.query("UPDATE users SET suggested_sign_in_email = $1 WHERE phone = '0002'", [staged]);
        await pool.query("UPDATE users SET verified_sign_in_email = $1 WHERE phone = '0001'", [verified]);
        await pool.query("UPDATE users SET worker_sign_in_email = $1 WHERE phone = '0003'", [conflict]);
        await pool.query("UPDATE users SET suggested_sign_in_email = $1 WHERE phone = '0006'", [conflict]);
      }
      if (previousVersion === '0038_verified_worker_email') {
        const suggested = 'legacy-assigned@example.test';
        const verified = 'legacy-verified@example.test';
        const duplicate = 'legacy-duplicated@example.test';
        fixture.legacyWorkerEmails = { suggested, verified, duplicate };
        await pool.query("UPDATE users SET suggested_sign_in_email = $1 WHERE phone = '0003'", [suggested]);
        await pool.query("UPDATE users SET verified_sign_in_email = $1 WHERE phone = '0005'", [verified]);
        await pool.query(
          `INSERT INTO users (tenant_id, name, phone, role, password_hash, suggested_sign_in_email)
           SELECT tenant_id, name, duplicates.phone, role, password_hash, $1
           FROM users CROSS JOIN (VALUES ('0039-old-a'), ('0039-old-b')) AS duplicates(phone)
           WHERE users.phone = '0003'`, [duplicate],
        );
      }
      if (previousVersion === catalogFieldsMigration) {
        fixture.legacyWhatsApp = '+12025550170';
        await pool.query('UPDATE parties SET phone = $1, default_whatsapp_number = $2 WHERE id = $3',
          ['Legacy phone', fixture.legacyWhatsApp, fixture.customer]);
      }
      await seedHistoricalReceipt(pool, fixture, !previousVersion.startsWith('0013'),
        [documentMigration, '0035_owner_mfa', '0050_unexpected_receipt_products'].includes(previousVersion));
      if (hostingerEmailOnly && ['0042_managed_user_profile_photos', '0044_staff_direct_notifications'].includes(previousVersion)) {
        const { rows: [job] } = await pool.query(
          `INSERT INTO export_jobs (tenant_id, warehouse_id, kind, status, requested_by, storage_provider, object_key, file_name)
           SELECT tenant_id, $1, 'purchase_order', 'completed', id, 'local', 'legacy.xlsx', 'legacy.xlsx'
           FROM users WHERE phone = '0001' RETURNING id`, [fixture.warehouse]);
        await pool.query(
          `INSERT INTO document_email_deliveries (tenant_id, warehouse_id, document_job_id, recipient, status, first_attempt_at)
           SELECT tenant_id, warehouse_id, id, 'legacy@example.test', 'queued', now() FROM export_jobs WHERE id = $1`, [job.id]);
        fixture.legacyEmail = (await pool.query('SELECT id, send_key, first_attempt_at FROM document_email_deliveries')).rows[0];
      }
      if (['0031_office_password_recovery', '0034_staff_invitations', '0046_office_attention'].includes(previousVersion)) {
        const refreshToken = randomBytes(32).toString('hex');
        const deviceId = randomUUID();
        const { rows: [legacy] } = await pool.query(
          `INSERT INTO auth_sessions (tenant_id, user_id, device_id, refresh_token_hash, expires_at)
           SELECT tenant_id, id, $1, $2, now() + interval '1 day' FROM users WHERE phone = '0001'
           RETURNING id`, [deviceId, createHash('sha256').update(refreshToken).digest('hex')],
        );
        const stored = { id: legacy.id, refreshToken, deviceId };
        if (previousVersion === '0034_staff_invitations') fixture.legacyMfaSession = stored;
        else fixture.legacyOfficeSession = stored;
      }
      if (previousVersion === '0050_unexpected_receipt_products') {
        fixture.previousApproval = await require('../../server/test/customer-delivery-upgrade.cjs').seedPreviousApproval(pool, fixture);
      }
      if (previousVersion === '0058_expense_pdf') {
        const { rows:[legacy] } = await pool.query(`INSERT INTO expenses(tenant_id,warehouse_id,expense_no,amount,currency,expense_date,category_id,no_invoice_note,recorded_by,created_by)
          SELECT u.tenant_id,$1,'EXP-LEGACY-0058',17.60,'CNY','2026-12-19',c.id,'Legacy documented exception',u.id,u.id
          FROM users u JOIN expense_categories c ON c.tenant_id=u.tenant_id WHERE u.phone='0001' LIMIT 1 RETURNING id`,[fixture.warehouse]);
        const { rows:[job] } = await pool.query(`INSERT INTO export_jobs(tenant_id,warehouse_id,kind,filters,status,requested_by,storage_provider,object_key,file_name)
          SELECT tenant_id,$1,'expense_pdf',$2,'completed',id,'local','legacy-expense.pdf','legacy-expense.pdf' FROM users WHERE phone='0001' RETURNING id`,
          [fixture.warehouse,JSON.stringify({expenseId:legacy.id})]);
        fixture.legacyExpense={id:legacy.id,jobId:job.id};
      }
      if (previousVersion === '0059_expense_owner_actions') {
        const {rows:[legacy]}=await pool.query(`INSERT INTO expenses(tenant_id,warehouse_id,expense_no,amount,currency,expense_date,category_id,no_invoice_note,recorded_by,created_by,deleted_at,deleted_by,version)
          SELECT u.tenant_id,$1,'EXP-TRASH-LEGACY',29.95,'CNY','2027-01-01',c.id,'Legacy exception',u.id,u.id,now()-interval '5 days',u.id,3
          FROM users u JOIN expense_categories c ON c.tenant_id=u.tenant_id WHERE u.phone='0001' LIMIT 1 RETURNING id,deleted_at`,[fixture.warehouse]);
        fixture.legacyTrashedExpense=legacy;
      }
      const before = await historicalRecords(pool);
      const applied = await runMigrations(pool, role);
      const expected = [
        '0014_receipt_reviews', '0015_held_receipt_stock_release',
        '0016_receiving_discrepancies_supplier_evidence', '0017_receipt_approval_accountability',
        staffMigration, documentMigration, whatsappMigration, catalogMigration, deleteMigration, trashMigration, catalogFieldsMigration, partyContactsMigration,
        partyPhotosMigration, '0027_invoice_intake', '0028_expense_category_trash', '0029_office_profile_photos', '0030_verified_office_email', '0031_office_password_recovery', '0032_account_devices_and_activity', '0033_office_workspace_preferences', '0034_staff_invitations', '0035_owner_mfa',
        '0036_office_staged_sign_in_email', '0037_document_email',
        '0038_verified_worker_email', '0039_admin_assigned_worker_email', '0040_owner_managed_sign_in', '0041_optional_invitation_phone',
        '0042_managed_user_profile_photos',
        '0043_manual_trash_purge',
        '0044_staff_direct_notifications', '0045_hostinger_receipt_email', '0046_office_attention', '0047_sign_in_protection',
        '0048_worker_catalog_photo_access', '0049_worker_session_week', '0050_unexpected_receipt_products', '0051_customer_deliveries', '0052_customer_delivery_reminders', '0053_customer_evidence_targets', '0054_customer_delivery_excel', '0055_bulk_customer_deliveries', '0056_worker_receiving_notifications', '0057_purchase_order_pdf', '0058_expense_pdf', '0059_expense_owner_actions', '0060_expense_trash', '0061_order_expense_documents',
      ];
      assert.deepEqual(applied, expected.filter(migration => migration > previousVersion));
      assert.deepEqual(await historicalRecords(pool), before);
      if (fixture.legacyTrashedExpense) {
        const {rows:[row]}=await pool.query(`SELECT t.kind,t.warehouse_id,t.deleted_at,t.record_data,
          extract(epoch FROM t.expires_at-t.deleted_at)::integer AS retention FROM system_trash t WHERE t.record_id=$1`,[fixture.legacyTrashedExpense.id]);
        assert.equal(row.kind,'expense');assert.equal(row.warehouse_id,fixture.warehouse);
        assert.deepEqual(row.deleted_at,fixture.legacyTrashedExpense.deleted_at);assert.deepEqual(row.record_data,{version:3});assert.equal(row.retention,720*3600);
        console.log('PASS 0059 to 0060 backfills previously deleted expense without resetting its 30-day retention window.');
      }
      if (fixture.legacyExpense) {
        const {rows:[row]}=await pool.query(`SELECT e.amount::text,e.expense_date::text,e.version,e.deleted_at,j.expense_version,j.expense_pdf_layout_version
          FROM expenses e JOIN export_jobs j ON j.id=$2 WHERE e.id=$1`,[fixture.legacyExpense.id,fixture.legacyExpense.jobId]);
        assert.deepEqual(row,{amount:'17.60',expense_date:'2026-12-19',version:1,deleted_at:null,expense_version:1,expense_pdf_layout_version:1});
        console.log('PASS 0058 to 0059 upgrade retains expense values and pins the existing PDF revision.');
      }

      if (previousPhoto) {
        assert.deepEqual((await pool.query('SELECT image_bytes FROM office_profile_photos')).rows, [{ image_bytes: previousPhoto }]);
      }
      if (previousVersion === catalogFieldsMigration) {
        const { rows: [contact] } = await pool.query('SELECT phone, default_whatsapp_number, email FROM parties WHERE id = $1', [fixture.customer]);
        assert.deepEqual(contact, { phone: 'Legacy phone', default_whatsapp_number: fixture.legacyWhatsApp, email: null });
      }
      if (fixture.legacyEmail) {
        const { rows } = await pool.query('SELECT id, send_key, first_attempt_at, transport, status FROM document_email_deliveries');
        assert.deepEqual(rows, [{ ...fixture.legacyEmail, transport: 'resend', status: 'queued' }]);
        assert.equal((await pool.query("SELECT * FROM claim_document_email('hostinger')")).rowCount, 0);
        await pool.query('DELETE FROM document_email_deliveries WHERE id = $1', [fixture.legacyEmail.id]);
      }
    }
    assert.deepEqual(await runMigrations(pool, role), []);
    assert.equal((await pool.query('SELECT count(*) FROM staff_invitations')).rows[0].count, fixture.legacyInvitation ? '1' : '0');
    assert.equal((await pool.query('SELECT count(*) FROM owner_mfa')).rows[0].count, '0');
    assert.equal((await pool.query('SELECT count(*) FROM receipt_whatsapp_deliveries')).rows[0].count, '0');
    assert.equal((await pool.query('SELECT count(*) FROM document_email_deliveries')).rows[0].count, '0');
    if ([documentMigration, '0035_owner_mfa', '0050_unexpected_receipt_products'].includes(previousVersion)) {
      assert.equal((await pool.query('SELECT count(*) FROM receipt_approvals')).rows[0].count, '1');
    }
    assert.equal((await pool.query('SELECT count(*) FROM warehouses WHERE receipt_review_enabled')).rows[0].count, '0');

    dbUrl.username = role; dbUrl.password = secret;
    Object.assign(process.env, {
      DATABASE_URL: dbUrl.href, MIGRATION_DATABASE_URL: '',
      JWT_SECRET: randomBytes(32).toString('hex'), PORT: '3000',
      DEPLOYMENT_PROFILE: profile, INVOICE_AI_PROVIDER: 'sample',
      ACCOUNT_PASSWORD_RESET_ORIGIN: 'https://office.example.test', STAFF_INVITATION_ORIGIN: 'https://office.example.test',
      OWNER_MFA_ENCRYPTION_KEY: randomBytes(32).toString('hex'),
      STORAGE_DRIVER: 'local', STORAGE_LOCAL_DIR: storage,
    });
    const waSecret = 'synthetic-whatsapp-signing-key';
    Object.assign(process.env, { WHATSAPP_ENABLED: 'false', WHATSAPP_APP_SECRET: waSecret,
      WHATSAPP_VERIFY_TOKEN: 'synthetic-verify', WHATSAPP_PHONE_NUMBER_ID: '123456', WHATSAPP_BUSINESS_ACCOUNT_ID: '123999',
      DOCUMENT_EMAIL_ENABLED: 'false', DOCUMENT_EMAIL_PROVIDER: 'resend' });
    const { WhatsAppProvider } = server('./dist/modules/customer-whatsapp/whatsapp-provider');
    const { WhatsAppDeliveryService } = server('./dist/modules/customer-whatsapp/whatsapp-delivery.service');
    const { StorageService } = server('./dist/platform/storage.service');
    const { AppModule } = server('./dist/app.module');
    const { StaffPushProviders } = server('./dist/modules/staff-notifications/staff-push.providers');
    const { StaffNotificationsService } = server('./dist/modules/staff-notifications/staff-notifications.service');
    const { RealtimeService } = server('./dist/modules/realtime/realtime.service');
    const { DatabaseService } = server('./dist/platform/database.service');
    const { JobsService } = server('./dist/modules/jobs/jobs.service');
    const { ExtractionService } = server('./dist/modules/invoice-ingestion/extraction.service');
    api = await NestFactory.create(AppModule, { logger: ["error"], abortOnError: false, rawBody: true });
    const { AccountEmailProvider } = server('./dist/modules/auth/account-email.provider');
    const recoveryLinks = new Map(), recoveryAttempts = new Map();
    const invitationMessages = new Map(), invitationAttempts = new Map();
    let failMail = false, mailEnabled = true;
    function simulateMail(mail) {
      Object.defineProperty(mail, 'available', { get: () => mailEnabled });
      mail.send = async (email, subject, text, markup) => {
        const recovery = subject === 'Reset your Jahez Office password';
        const invitation = subject === 'Your Jahez Office invitation' || subject === 'Your Jahez Worker Mobile invitation';
        if (invitation) invitationAttempts.set(email, (invitationAttempts.get(email) ?? 0) + 1);
        if (recovery) recoveryAttempts.set(email, (recoveryAttempts.get(email) ?? 0) + 1);
        if (failMail) {
          failMail = false;
          throw new (server('@nestjs/common').ServiceUnavailableException)();
        }
        if (recovery) recoveryLinks.set(email, text.split('\n\n')[1]);
        else if (invitation) invitationMessages.set(email, { subject, text, html: markup?.html });
      };
    }
    simulateMail(api.get(AccountEmailProvider));
    const delivery = { link: email => recoveryLinks.get(email),
      attempts: email => recoveryAttempts.get(email) ?? 0,
      invitationMessage: email => invitationMessages.get(email),
      invitationLink: email => invitationMessages.get(email)?.text.match(/^Accept invitation: (\S+)$/m)?.[1],
      invitationAttempts: email => invitationAttempts.get(email) ?? 0, failOnce: () => { failMail = true; },
      setAvailable: value => { mailEnabled = value; } };
    api.setGlobalPrefix('api/v1');
    api.get(RealtimeService).attach(api.getHttpServer());
    await api.listen(0, '127.0.0.1');
    worker = await NestFactory.createApplicationContext(AppModule, { logger: ["error"], abortOnError: false });
    simulateMail(worker.get(AccountEmailProvider));
    const storageProvider = api.get(StorageService).writeProvider;
    const originalPut = storageProvider.put.bind(storageProvider);
    let failWrite = false;
    storageProvider.put = (...args) => {
      if (failWrite) {
        failWrite = false;
        throw new Error('Synthetic private storage outage');
      }
      return originalPut(...args);
    };
    const reportStorage = worker.get(StorageService).writeProvider;
    const originalReportWrite = reportStorage.put.bind(reportStorage);
    let failVoucherFor;
    reportStorage.put = async (key, ...args) => {
      if (failVoucherFor && key.endsWith('.pdf')) {
        const id = key.split('/').at(-1).slice(0, -4);
        const target = await pool.query('SELECT approval_receipt_id FROM export_jobs WHERE id = $1', [id]);
        if (target.rows[0]?.approval_receipt_id === failVoucherFor) {
          failVoucherFor = undefined;
          throw new Error('Synthetic voucher storage outage');
        }
      }
      return originalReportWrite(key, ...args);
    };
    const catalog = server('./dist/modules/exports/reports/catalog-photo');
    const originalCatalogPhoto = catalog.loadCatalogPhoto;
    const syntheticPhoto = await readFile(join(__dirname, '../../server/dist/assets/receipt-documents/voucher-logo.png'));
    catalog.loadCatalogPhoto = (url, signal) => url === fixture.productPhoto
      ? Promise.resolve({ buffer: syntheticPhoto, extension: 'png' }) : originalCatalogPhoto(url, signal);
    const pushes = new Map();
    const pushSounds = new Map();
    const simulatedFailures = new Map();
    const simulatedExpirations = new Map();
    let failNextNoticeTo, expireNextNoticeTo;
    const vapidPublicKey = staffBrowser ? server('web-push').generateVAPIDKeys().publicKey : 'synthetic';
    api.get(StaffPushProviders).availability = () => ({ apns: true, xiaomi: true, web: true, vapidPublicKey });
    worker.get(StaffPushProviders).send = async (provider, target, id, audible) => {
      pushSounds.set(id, audible);
      const destination = target.token ?? target.endpoint;
      const seen = pushes.get(id) ?? [];
      pushes.set(id, [...seen, destination]);
      if (simulatedFailures.get(id) === destination) {
        simulatedFailures.delete(id);
        throw new Error('Synthetic provider outage');
      }
      return simulatedExpirations.get(id) === destination ? 'expired' : 'accepted';
    };
    let failStaffEnqueue = false;
    const queue = api.get(JobsService);
    const originalSend = queue.send.bind(queue);
    let pauseDeliveryEnqueue = false;
    queue.send = async (...args) => {
      if (args[0] === 'staff.notifications' && args[1].notificationId) {
        if (failNextNoticeTo) simulatedFailures.set(args[1].notificationId, failNextNoticeTo);
        if (expireNextNoticeTo) simulatedExpirations.set(args[1].notificationId, expireNextNoticeTo);
        failNextNoticeTo = expireNextNoticeTo = undefined;
      }
      if (failStaffEnqueue && args[0] === 'staff.notifications') {
        failStaffEnqueue = false;
        await originalSend(...args);
        throw new Error('Synthetic failure after transactional notification enqueue');
      }
      if (pauseDeliveryEnqueue && args[0] === 'invoice.extract' && args[1].version !== undefined) {
        pauseDeliveryEnqueue = false;
        throw new Error('Synthetic queue outage');
      }
      return originalSend(...args);
    };
    const extractor = worker.get(ExtractionService);
    const originalExtract = extractor.extract.bind(extractor);
    let failDeliveryExtraction = false;
    extractor.extract = (...args) => {
      if (failDeliveryExtraction && args[3] === 'delivery_note') throw new Error('Synthetic extractor outage');
      return originalExtract(...args);
    };
    const waFiles = new Map(), waResponses = new Map(), waBeforeUpload = new Map(), waMessages = [];
    const waWorker = worker.get(WhatsAppProvider);
    const waApi = api.get(WhatsAppDeliveryService);
    const recordWhatsAppApproval = waApi.recordApproval.bind(waApi);
    let failWhatsAppFor;
    waApi.recordApproval = async (...args) => {
      await recordWhatsAppApproval(...args);
      if (args[3] === failWhatsAppFor) {
        failWhatsAppFor = undefined;
        throw new Error('Synthetic failure after writing the WhatsApp approval intent');
      }
    };
    const webhooks = (await api.getUrl()) + '/api/v1/webhooks/whatsapp';
    waWorker.upload = async (bytes, name) => {
      waFiles.set(name, bytes);
      const before = waBeforeUpload.get(name);
      waBeforeUpload.delete(name);
      if (before) await before();
      return { mediaId: '456789' };
    };
    waWorker.send = async payload => {
      waMessages.push(payload);
      return waResponses.get(payload.reference)?.shift() ?? { status: 'accepted', messageId: 'wamid.' + payload.attemptId };
    };
    await worker.get(JobsService).startConsuming();
    if (hostingerEmailOnly) {
      const { checkHostingerReceiptEmail } = require('./hostinger-receipt-email-checks.cjs');
      const { DocumentEmailService } = server('./dist/modules/document-email/document-email.service');
      await checkHostingerReceiptEmail(makeApi(await api.getUrl()), fixture, pool,
        () => worker.get(DocumentEmailService).sweep(), server('nodemailer'));
      return;
    }
    let emailHooks;
    if (documentEmailOnly || orderPdfBrowser || directDocumentsBrowser || process.argv.includes('--customer-deliveries')) {
      const { checkDocumentEmail, simulatedEmail } = require('./document-email-checks.cjs');
      const { DocumentEmailProvider } = server('./dist/modules/document-email/document-email.provider');
      const { DocumentEmailService } = server('./dist/modules/document-email/document-email.service');
      const secret = 'whsec_' + randomBytes(32).toString('base64');
      process.env.DOCUMENT_EMAIL_WEBHOOK_SECRET = secret;
      const origin = await api.getUrl();
      const fake = simulatedEmail(secret, server('svix').Webhook, origin);
      fake.install(api.get(DocumentEmailProvider));
      fake.install(worker.get(DocumentEmailProvider));
      emailHooks = { ...fake, sweep: () => worker.get(DocumentEmailService).sweep() };
      if (documentEmailOnly) {
        await checkDocumentEmail(makeApi(origin), fixture, pool, emailHooks);
        return;
      }
    }
    if (staffBrowser) {
      const { checkStaffInboxBrowser } = require('./staff-inbox-browser.cjs');
      const origin = await api.getUrl();
      await checkStaffInboxBrowser(makeApi(origin), origin, fixture, pool);
      return;
    }
    const hooks = {
      enableReceiptReview: () => pool.query('UPDATE warehouses SET receipt_review_enabled = true WHERE id = $1', [fixture.warehouse]),
      whatsapp: {
        files: waFiles,
        responses: waResponses,
        enable: (enabled = true) => {
          api.get(WhatsAppProvider).sender = waWorker.sender = () => enabled ? { provider: 'meta', senderId: '123456' } : undefined;
        },
        beforeUpload: (reference, callback) => waBeforeUpload.set('goods-receipt-' + reference + '.pdf', callback),
        sends: reference => waMessages.filter(value => value.reference === reference),
        failApprovalIntent: id => { failWhatsAppFor = id; },
        failVoucher: id => { failVoucherFor = id; },
        sweep: () => worker.get(WhatsAppDeliveryService).sweep(),
        process: id => worker.get(WhatsAppDeliveryService).process(id),
        dueNow: id => pool.query('UPDATE receipt_whatsapp_deliveries SET due_at=now() WHERE receipt_id=$1', [id]),
        counts: async id => (await pool.query(`SELECT
          (SELECT count(*)::int FROM receipt_whatsapp_deliveries WHERE receipt_id=$1) AS intents,
          (SELECT count(*)::int FROM receipt_approvals WHERE receipt_id=$1) AS approvals,
          (SELECT count(*)::int FROM stock_movements WHERE ref_id=$1 AND kind='receipt') AS posts`, [id])).rows[0],
        callbacks: async id => (await pool.query('SELECT count(*)::int AS count FROM receipt_whatsapp_callbacks WHERE attempt_id=$1', [id])).rows[0].count,
        challenge: async () => {
          const path = webhooks + '?hub.mode=subscribe&hub.challenge=1234&hub.verify_token=';
          assert.equal((await fetch(path + 'invalid')).status, 403);
          assert.equal(await (await fetch(path + 'synthetic-verify')).text(), '1234');
        },
        callback: async (status, options = {}) => {
          const body = JSON.stringify({ object: 'whatsapp_business_account', entry: [{ id: '123999',
            changes: [{ field: 'messages', value: { metadata: { phone_number_id: options.wrongSender ? '123777' : '123456' },
              statuses: [status],
            } }] }] });
          const hmac = createHmac('sha256', options.invalid ? 'invalid' : waSecret).update(body).digest('hex');
          const response = await fetch(webhooks, { method: 'POST', headers: { 'Content-Type': 'application/json',
            'x-hub-signature-256': 'sha256=' + hmac }, body });
          assert.equal(response.status, options.invalid ? 403 : 200);
        },
      },
      documents: {
        profile,
        failNextVoucherWrite: receiptId => { failVoucherFor = receiptId; },
        jobCount: async (receiptId, type) => (await pool.query(
          'SELECT count(*)::integer AS count FROM export_jobs WHERE approval_receipt_id = $1 AND kind = $2',
          [receiptId, type])).rows[0].count,
        historical: async () => (await pool.query(
          `SELECT id FROM receipts WHERE warehouse_id = $1 AND status = 'confirmed'
           AND released_at IS NULL ORDER BY created_at LIMIT 1`, [fixture.warehouse])).rows[0],
      },
      staff: {
        audible: id => pushSounds.get(id),
        bindingGeneration: async (provider, installation) => (await pool.query('SELECT generation FROM staff_push_bindings WHERE provider=$1 AND installation_id=$2', [provider, installation])).rows[0]?.generation,
        rejectNextEnqueue: () => { failStaffEnqueue = true; },
        count: async (order, operation) => (await pool.query(
          `SELECT (SELECT count(*) FROM receipts WHERE order_id = $1) AS receipts,
             (SELECT count(*) FROM client_operations WHERE operation_id = $2) AS operations,
             (SELECT count(*) FROM staff_notifications n JOIN receipt_reviews r ON r.id = n.review_id WHERE r.order_id = $1) AS notices,
             (SELECT count(*) FROM pgboss.job WHERE name = 'staff.notifications' AND data ? 'notificationId'
               AND NOT EXISTS (SELECT 1 FROM staff_notifications n WHERE n.id::text = data->>'notificationId')) AS orphan_jobs`, [order, operation])).rows[0],
        age: (id, minutes) => pool.query(
          "UPDATE receipt_review_history SET created_at = now() - make_interval(secs => $2::double precision * 60) WHERE review_id = $1", [id, minutes],
        ),
        sweep: () => worker.get(StaffNotificationsService).sweep(),
        deliver: id => worker.get(StaffNotificationsService).deliver(id),
        isCurrent: async id => (await pool.query(
          `SELECT staff_signal_is_current(id, tenant_id, warehouse_id, recipient_id, recipient_role) AS current
           FROM staff_notifications WHERE id = $1`, [id])).rows[0]?.current,
        attempts: id => pushes.get(id) ?? [],
        failOnce: token => { failNextNoticeTo = token; },
        expire: token => { expireNextNoticeTo = token; },
        waitForRetry: async id => (await pool.query(
          `UPDATE pgboss.job SET start_after = now()
           WHERE name = 'staff.notifications' AND data->>'notificationId' = $1 AND state = 'retry'
           RETURNING id`, [id])).rowCount === 1,
        isDetached: async (provider, installation) => (await pool.query(
          'SELECT target IS NULL AS detached FROM staff_push_bindings WHERE provider = $1 AND installation_id = $2',
          [provider, installation],
        )).rows[0]?.detached,
        until: (check, label, timeout) => poll(check, Boolean, label, timeout),
        socket: async token => {
          const socket = io(await api.getUrl(), { auth: { token }, transports: ['websocket'], autoConnect: false, reconnection: false });
          clients.push(socket);
          const connected = new Promise((resolve, reject) => {
            const timeout = setTimeout(() => reject(new Error('Staff socket connection timed out')), 5000);
            socket.once('connect', () => { clearTimeout(timeout); resolve(); });
          });
          socket.connect();
          await connected;
          return socket;
        },
      },
      checkReleaseLedger: async (held, workerId) => {
        const result = await pool.query(
          `SELECT created_by, cartons, qty FROM stock_movements WHERE kind = 'receipt' AND ref_id = $1`, [held.id]);
        assert.deepEqual(result.rows, [{ created_by: workerId, cartons: 16, qty: 400 }]);
        const events = await pool.query('SELECT action FROM sync_changes WHERE entity_id = $1 ORDER BY seq', [held.id]);
        assert.deepEqual(events.rows, [{ action: 'receipt.submitted' }, { action: 'receipt.confirmed' }]);
      },
      accountability: {
        age: reviewId => pool.query(
          "UPDATE receipt_review_history SET created_at = now() - interval '3 hours' WHERE review_id = $1 AND action <> 'viewed'",
          [reviewId],
        ),
        loseWarehouse: (userId, warehouseId) => pool.query(
          'DELETE FROM memberships WHERE user_id = $1 AND warehouse_id = $2', [userId, warehouseId],
        ),
        addWarehouse: (userId, warehouseId) => pool.query(
          'INSERT INTO memberships(tenant_id, user_id, warehouse_id) SELECT tenant_id, $1, id FROM warehouses WHERE id = $2',
          [userId, warehouseId],
        ),
        verify: async (receiptId, reviewId, fixture) => {
          const rows = await pool.query(
            "SELECT (SELECT count(*) FROM receipt_approvals WHERE receipt_id = $1) AS approvals, (SELECT count(*) FROM stock_movements WHERE ref_id = $1 AND kind = 'receipt') AS releases",
            [receiptId],
          );
          assert.deepEqual(rows.rows[0], { approvals: '1', releases: '1' });
          const actions = await pool.query(
            "SELECT after FROM audit_events WHERE entity_id = $1 AND action = 'receipt.review.reassigned' ORDER BY created_at",
            [reviewId],
          );
          assert.deepEqual(actions.rows.map(event => event.after.previousAssigneeId), [null, fixture.traderId]);
          const client = await pool.connect();
          try {
            await client.query('BEGIN');
            await client.query(`SET LOCAL ROLE "${role}"`);
            const setActor = user => client.query("SELECT set_config('app.tenant_id', $1, true), set_config('app.user_id', $2, true)",
              [fixture.workerUser.tenantId, user]);
            await setActor(fixture.workerUser.id);
            assert.equal((await client.query('SELECT receipt_id FROM receipt_approvals WHERE receipt_id = $1', [receiptId])).rowCount, 0);
            await setActor(fixture.ownerId);
            assert.equal((await client.query('SELECT receipt_id FROM receipt_approvals WHERE receipt_id = $1', [receiptId])).rowCount, 1);
            for (const sql of ['UPDATE receipt_approvals SET snapshot = NULL', 'DELETE FROM receipt_approvals', 'TRUNCATE receipt_approvals']) {
              await client.query('SAVEPOINT immutable_approval');
              await assert.rejects(client.query(sql), { code: '42501' });
              await client.query('ROLLBACK TO SAVEPOINT immutable_approval');
            }
          } finally {
            await client.query('ROLLBACK');
            client.release();
          }
        },
      },
      checkReviewPrivileges: async (id, workerUser) => {
        const client = await pool.connect();
        try {
          await client.query('BEGIN');
          await client.query(`SET LOCAL ROLE "${role}"`);
          await client.query("SELECT set_config('app.tenant_id', $1, true), set_config('app.user_id', $2, true)",
            [workerUser.tenantId, workerUser.id]);
          assert.equal((await client.query('SELECT id FROM receipt_reviews WHERE id = $1', [id])).rowCount, 1);
          for (const statement of [
            'UPDATE receipt_review_history SET note = NULL', 'DELETE FROM receipt_review_history',
            'UPDATE receipt_review_revisions SET revision = 1', 'DELETE FROM receipt_review_revisions',
          ]) {
            await client.query('SAVEPOINT privilege_check');
            await assert.rejects(client.query(statement), { code: '42501' });
            await client.query('ROLLBACK TO SAVEPOINT privilege_check');
          }
          await client.query("SELECT set_config('app.user_id', $1, true)", [randomUUID()]);
          assert.equal((await client.query('SELECT id FROM receipt_reviews WHERE id = $1', [id])).rowCount, 0);
          assert.equal((await client.query('SELECT id FROM receipt_review_history WHERE review_id = $1', [id])).rowCount, 0);
        } finally {
          await client.query('ROLLBACK');
          client.release();
        }
      },
      trash: {
        expire: id => pool.query("UPDATE system_trash SET expires_at = now() - interval '1 second' WHERE id = $1", [id]),
        expirePhoto: (tenant, url) => pool.query(
          "UPDATE system_trash SET expires_at = now() - interval '1 second' WHERE tenant_id = $1 AND kind = 'product_photo' AND record_data->>'photo_url' = $2",
          [tenant, url]),
        purge: () => worker.get(DatabaseService).query('SELECT purge_expired_trash()'),
        assertPurged: async (id, record, tenant) => {
          assert.equal((await pool.query('SELECT id FROM system_trash WHERE id = $1', [id])).rowCount, 0);
          const old = await pool.query("SELECT count(*) FROM audit_events WHERE tenant_id = $1 AND entity_id = $2 AND entity = 'product' AND (before IS NOT NULL OR after IS NOT NULL)", [tenant, record]);
          assert.equal(old.rows[0].count, '0');
        },
        assertManualAudit: async (record, tenant) => {
          const { rows } = await pool.query("SELECT before, after FROM audit_events WHERE tenant_id = $1 AND entity_id = $2 AND entity = 'trash' AND action = 'product.permanently_deleted'", [tenant, record]);
          assert.deepEqual(rows, [{ before: null, after: null }]);
        },
      },
      failNextStorageWrite: () => { failWrite = true; },
      pauseNextDeliveryEnqueue: () => { pauseDeliveryEnqueue = true; },
      setDeliveryExtractionFailure: value => { failDeliveryExtraction = value; },
    };
    if (signInProtection) {
      await require('./sign-in-protection-checks.cjs').checkSignInProtection(await api.getUrl(), fixture, pool);
      return;
    }
    if (mfaOnly) {
      await require('./owner-mfa-checks.cjs').checkOwnerMfa(makeApi(await api.getUrl()), fixture, pool);
      return;
    }
    if (invitationsOnly) {
      await require('./staff-invitation-checks.cjs').checkStaffInvitations(makeApi(await api.getUrl()), fixture, pool, delivery);
      return;
    }
    if (managedSignInOnly) {
      await require('./worker-email-checks.cjs').checkManagedSignIn(makeApi(await api.getUrl()), fixture, pool, delivery);
      return;
    }
    if (reviewsBrowser || orderPdfBrowser || deliveryBrowser || attentionBrowser || reconciliationBrowser || settingsBrowser || mfaBrowser || signInBrowser) {
      const { checkReviewQueueBrowser } = require('./review-queue-browser.cjs');
      const origin = await api.getUrl();
      const request = makeApi(origin);
      const testDelivery = deliveryBrowser ? (accounts, browser) =>
        require('./receipt-documents-browser.cjs').checkReceiptDocumentsBrowser(
          request, fixture, accounts, browser, Workbook, hooks.whatsapp, pool,
        ) : undefined;
      const checkSettings = settingsBrowser ? (accounts, browser) =>
        require('./expense-category-checks.cjs').checkSettingsBrowser(request, fixture, accounts, browser, delivery, pool) : undefined;
      const checkMfa = mfaBrowser ? (accounts, browser) =>
        require('./owner-mfa-checks.cjs').checkOwnerMfaBrowser(fixture, accounts, browser) : undefined;
      const checkSignIn = signInBrowser ? (accounts, browser) =>
        require('./sign-in-protection-checks.cjs').checkSignInBrowser(fixture, accounts, browser, pool) : undefined;
      const checkReconciliation = reconciliationBrowser ? (accounts, browser) =>
        require('./invoice-reconciliation-browser.cjs').checkInvoiceReconciliationBrowser(request, fixture, accounts, browser, Workbook) : undefined;
      const checkAttention = attentionBrowser ? (accounts, browser) =>
        require('./office-attention-browser.cjs').checkOfficeAttention(request, fixture, accounts, browser, source, token => {
          const socket = io(origin, { auth: { token }, transports: ['websocket'], reconnection: false, timeout: 5_000 });
          return new Promise((resolve, reject) => {
            socket.once('connect', () => resolve(socket));
            socket.once('connect_error', error => { socket.close(); reject(error); });
          });
        }) : undefined;
      const checkUnexpected = unexpectedBrowser ? (accounts, browser) =>
        require('./unexpected-products-browser.cjs').checkUnexpectedProductsBrowser(request, fixture, accounts, browser) : undefined;
      if (directDocumentsBrowser || orderPdfBrowser) emailHooks.enable();
      const checkOrderPdf = orderPdfBrowser ? (accounts, browser) =>
        orderExpensesOnly ? require('./order-expenses-browser.cjs').checkOrderExpenses(request,fixture,accounts,browser,emailHooks,{pool,role}) :
        expensePdfBrowser ? require('./expense-documents-browser.cjs').checkExpenseDocuments(request, fixture, accounts, browser, emailHooks, { pool, role, orderExpensesBrowser }) :
        require('./purchase-order-documents-browser.cjs').checkPurchaseOrderDocuments(request, fixture, accounts, browser, emailHooks) : undefined;
      const checkDirect = directBrowser ? (accounts, browser) =>
        require('./customer-delivery-browser.cjs').checkCustomerDeliveryBrowser(request, fixture, accounts, browser, hooks, directDocumentsBrowser ? { mail: emailHooks, Workbook } : undefined) : undefined;
      await checkReviewQueueBrowser(request, origin, fixture, pool, checkOrderPdf ?? checkDirect ?? testDelivery ?? checkSettings ?? checkMfa ?? checkSignIn ?? checkReconciliation ?? checkAttention ?? checkUnexpected);
      return;
    }
    if (process.argv.includes('--customer-deliveries')) {
      const request = makeApi(await api.getUrl());
      const result = await require('../../server/test/customer-deliveries.cjs').checkCustomerDeliveries(request, fixture, pool, hooks);
      await require('../../server/test/customer-delivery-documents.cjs').checkCustomerDocuments(request, fixture, result, emailHooks);
      return;
    }
    if (process.argv.includes('--customer-delivery-schema')) {
      if (upgrade) {
        const { rows } = await pool.query(`SELECT r.source, a.snapshot->>'receiptNo' AS voucher FROM receipts r
          JOIN receipt_approvals a ON a.receipt_id = r.id WHERE r.receipt_no = 'LEGACY-RCPT'`);
        assert.deepEqual(rows, [{ source: 'purchase_order', voucher: 'LEGACY-RCPT' }]);
      }
      console.log('PASS customer delivery schema ' + (upgrade ? 'populated upgrade' : 'fresh'));
      return;
    }
    if (process.argv.includes('--unexpected-products') || process.argv.includes('--upgrade-unexpected-products')) {
      await require('../../server/test/unexpected-receipt-products.cjs').checkUnexpectedProducts(makeApi(await api.getUrl()), fixture, pool, hooks.enableReceiptReview);
      return;
    }
    if (process.argv.includes('--worker-session-week')) {
      await checkWorkerSessionWeek(makeApi(await api.getUrl()), fixture, pool);
      return;
    }
    if (process.argv.includes('--worker-product-photos')) {
      await checkWorkerProductPhotos(makeApi(await api.getUrl()), fixture, hooks.enableReceiptReview);
      return;
    }
    if (process.argv.includes('--worker-alerts-only')) {
      const request = makeApi(await api.getUrl());
      const login = phone => request('/auth/login', { json: { phone, password: fixture.password }, status: 201 });
      const [owner, trader, workerSession, other] = await Promise.all(['0001','0002','0003','0004'].map(login));
      await hooks.enableReceiptReview();
      await checkStaffNotifications(request, { ...fixture, owner: owner.accessToken, trader: trader.accessToken,
        worker: workerSession.accessToken, other: other.accessToken, reviewOwnerId: owner.user.id }, hooks.staff);
      console.log(`PASS ${profile} worker notifications (${upgrade ? 'populated upgrade' : 'fresh'}): receiving rollback, cancelled-order suppression, scoped inbox, audible receiving and office requests, token rotation and sound-change deduplication.`);
      return;
    }
    await require('./expense-category-checks.cjs').checkCategoryTrash(makeApi(await api.getUrl()), fixture, pool);
    await runWorkflows(await api.getUrl(), fixture, clients, hooks);
    await require('./worker-email-checks.cjs').checkManagedSignIn(makeApi(await api.getUrl()), fixture, pool, delivery);
    await require('./office-password-checks.cjs').checkOfficePasswords(makeApi(await api.getUrl()), fixture, delivery, pool);
    await require('./office-device-checks.cjs').checkOfficeDevices(makeApi(await api.getUrl()), fixture, pool, hooks.staff);
    await require('./office-workspace-checks.cjs').checkOfficeWorkspace(makeApi(await api.getUrl()), fixture, pool);
    await require('./staff-invitation-checks.cjs').checkStaffInvitations(makeApi(await api.getUrl()), fixture, pool, delivery);
    await require('./owner-mfa-checks.cjs').checkOwnerMfa(makeApi(await api.getUrl()), fixture, pool);
    console.log(`PASS ${profile} (${upgrade ? 'upgrade' : 'fresh'}): simulated WhatsApp, customer vouchers and receipt workbooks, staff inbox and simulated push, approval snapshots and accountability, receipt discrepancies, supplier evidence, held receiving and release, receipt reviews, private files, role and warehouse boundaries, purchase and expense imports, delivery-note extraction/retry/review/receiving, XLSX export, receipt live event, and REST catch-up`);
  } finally {
    clients.forEach(client => client.close());
    try {
      await Promise.all([worker?.close(), api?.close(), pool?.end()]);
    } finally {
      try {
        if (createdDatabase) await control.query(`DROP DATABASE "${name}" WITH (FORCE)`);
        if (createdRole) await control.query(`DROP ROLE "${role}"`);
      } finally {
        await control.end();
        await rm(storage, { recursive: true, force: true });
      }
    }
  }
}

main().catch(error => {
  console.error(error.stack || error.message);
  if (error.cause) console.error(error.cause);
  process.exitCode = 1;
});
