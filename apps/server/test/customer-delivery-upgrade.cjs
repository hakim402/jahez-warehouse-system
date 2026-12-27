const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const { approvalDetails } = require('./receipt-approval-fixture.cjs');

// Populate the 0050-format operation and snapshot before migration. This normalized
// body is the wire fingerprint persisted by the previous PO receiver.
async function seedPreviousApproval(pool, fixture) {
  const { rows: [row] } = await pool.query(`SELECT r.*, l.id AS line, l.order_line_id, l.product_id,
    op.operation_id, a.review_id, a.approved_at FROM receipts r JOIN receipt_lines l ON l.receipt_id=r.id
    JOIN client_operations op ON op.receipt_id=r.id JOIN receipt_approvals a ON a.receipt_id=r.id
    WHERE r.receipt_no='LEGACY-RCPT'`);
  const warehouseId = row.warehouse_id, orderId = row.order_id;
  const normalized = { warehouseId, orderId, lines: [{ orderLineId: row.order_line_id, productId: null,
    cartons: 2, lengthCm: null, widthCm: null, heightCm: null, weightKg: null, condition: 'ok', brand: null, size: null }], receivedAt: null };
  const hash = createHash('sha256').update(JSON.stringify(normalized)).digest('hex');
  await pool.query('UPDATE client_operations SET request_hash=$2 WHERE operation_id=$1', [row.operation_id, hash]);
  const snapshot = {
    ...approvalDetails(), receiptNo: row.receipt_no, receiptId: row.id, reviewId: row.review_id,
    warehouseId, orderId, customerId: fixture.customer, approvedAt: row.approved_at, arrivedAt: row.received_at,
    approvedBy: row.received_by, actualRevision: 1,
    lines: [{ receiptLineId: row.line, orderLineId: row.order_line_id, productId: row.product_id,
      nameEn: 'Historical appliances', nameAr: null, nameCn: null, modelNo: null, size: null, brand: null,
      lengthCm: null, widthCm: null, heightCm: null, cbm: null, weightKg: null, cartons: 2, totalUnits: 6,
      unitsPerCarton: 3, condition: 'ok' }],
    pricing: { decision: 'unpriced', currency: null, ratePerCbm: null, totalCost: null },
    totals: { cartons: 2, units: 6, cbm: null, weightKg: null },
  };
  await pool.query('UPDATE receipt_approvals SET snapshot=$2 WHERE receipt_id=$1', [row.id, snapshot]);
  return { id: row.id, warehouseId, snapshot: JSON.parse(JSON.stringify(snapshot)), payload: {
    warehouseId, orderId, clientOperationId: row.operation_id, lines: [{ orderLineId: row.order_line_id, cartons: 2 }],
  } };
}

async function verifyPreviousApproval(api, previous, password) {
  const token = (await api('/auth/login', { status: 201, json: { phone: '0006', password } })).accessToken;
  const replay = await api('/sync/push', { token, status: 201, json: { operations: [previous.payload] } });
  assert.deepEqual(replay.results[0].receipt, { id: previous.id, status: 'confirmed' });
  assert.deepEqual(await api('/warehouses/' + previous.warehouseId + '/receipt-reviews/' + previous.snapshot.reviewId + '/approval',
    { token }), previous.snapshot);
  const job = await api('/exports', { token, status: 201, json: {
    warehouseId: previous.warehouseId, kind: 'receipt_voucher', filters: { receiptId: previous.id },
  } });
  return { job, token };
}
module.exports = { seedPreviousApproval, verifyPreviousApproval };
