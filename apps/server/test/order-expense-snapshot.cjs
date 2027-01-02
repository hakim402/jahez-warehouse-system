const assert = require('node:assert/strict');
const { loadOrderExpenseSnapshot } = require('../dist/modules/exports/order-expense-snapshot');

const expense = { id: 'expense', version: 2, evidence: ['invoice', 'receipt'] };
function client(expenses = [expense], order = { id: 'order' }) {
  return { query: async sql => ({ rows: sql.includes('FROM orders') ? order ? [order] : [] : sql.includes('FROM expenses') ? expenses : [] }) };
}
(async () => {
  // JSONB reorders object keys; that must not invalidate unchanged documents.
  const expected = [{ evidence: ['invoice', 'receipt'], version: 2, id: 'expense' }];
  assert.deepEqual((await loadOrderExpenseSnapshot(client(), 'warehouse', 'order', expected)).expenses, [expense]);
  for (const snapshot of [[], [{ ...expense, version: 1 }], [{ ...expense, evidence: ['invoice'] }]]) {
    await assert.rejects(loadOrderExpenseSnapshot(client(), 'warehouse', 'order', snapshot), error => error.status === 409);
  }
  await assert.rejects(loadOrderExpenseSnapshot(client([], null), 'warehouse', 'order'), error => error.status === 404);
  await assert.rejects(loadOrderExpenseSnapshot(client([]), 'warehouse', 'order'), error => error.status === 409);
  await assert.rejects(loadOrderExpenseSnapshot(client(Array.from({ length: 201 }, () => expense)), 'warehouse', 'order'), error => error.status === 422);
  console.log('PASS order expense snapshot: JSONB key order, changed revisions/evidence/set, missing order, no expenses and packet count limit.');
})().catch(error => { console.error(error); process.exitCode = 1; });
