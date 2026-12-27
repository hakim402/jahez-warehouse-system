import { NotFoundException } from '@nestjs/common';
import type { PoolClient } from 'pg';

// Both customer channels use the private export and contacts frozen at approval.
export async function approvedVoucher(client: PoolClient, warehouse: string, receipt: string) {
  const { rows: [voucher] } = await client.query<{
    id: string; status: string; source: string; email: string | null; number: string | null;
  }>(
    `SELECT j.id, j.status, r.source, a.snapshot->>'customerEmail' AS email,
            NULLIF(a.snapshot->>'whatsAppNumber','') AS number
     FROM export_jobs j JOIN receipt_approvals a ON a.receipt_id = j.approval_receipt_id
     JOIN receipts r ON r.id = a.receipt_id AND r.warehouse_id = j.warehouse_id
     WHERE j.warehouse_id = $1 AND r.id = $2 AND j.kind = 'receipt_voucher'`, [warehouse, receipt],
  );
  if (!voucher) throw new NotFoundException('Approved voucher not found');
  return voucher;
}
