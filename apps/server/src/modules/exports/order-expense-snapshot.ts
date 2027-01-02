import { ConflictException, NotFoundException, UnprocessableEntityException } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { lockOrderExpenseSets } from '../expenses/expense-lock';

export type ExpenseRevision = { id: string; version: number; evidence: string[] };
export async function loadOrderExpenseSnapshot(client: PoolClient, warehouse: string, orderId: string, expected?: unknown) {
  await lockOrderExpenseSets(client, [orderId], 'read');
  const { rows: [order] } = await client.query(
    'SELECT id,order_no FROM orders WHERE id=$1 AND warehouse_id=$2', [orderId,warehouse]);
  if (!order) throw new NotFoundException('Order not found in this warehouse');
  const { rows } = await client.query<ExpenseRevision>(
    `SELECT e.id,e.version,ARRAY(SELECT f.id::text FROM files f WHERE f.tenant_id=e.tenant_id AND f.warehouse_id=e.warehouse_id
      AND (f.id=e.invoice_file_id OR (f.entity_type='expense' AND f.entity_id=e.id)) ORDER BY f.id) AS evidence
     FROM expenses e WHERE e.order_id=$1 AND e.warehouse_id=$2 AND e.deleted_at IS NULL ORDER BY e.id LIMIT 201`, [orderId,warehouse]);
  if (rows.length > 200) throw new UnprocessableEntityException('One expense packet supports up to 200 expenses; no partial packet was created');
  if (expected !== undefined && JSON.stringify(rows) !== JSON.stringify(Array.isArray(expected) ? expected.map(({ id, version, evidence }: ExpenseRevision) => ({ id, version, evidence })) : expected)) {
    throw new ConflictException('Order expenses changed. Prepare a new invoice PDF.');
  }
  if (!rows.length) throw new ConflictException('This order has no active expenses');
  return { order, expenses: rows };
}
