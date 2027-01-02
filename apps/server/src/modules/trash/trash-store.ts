import type { PoolClient } from 'pg';
import type { AuthenticatedUser } from '../tenancy/types';

export const trashKinds = ['product', 'customer', 'supplier', 'product_photo', 'party_photo', 'invoice_import', 'expense_category', 'expense'] as const;
export type TrashKind = typeof trashKinds[number];

export async function lockCatalog(client: PoolClient, tenantId: string) {
  await client.query("SELECT pg_advisory_xact_lock(hashtextextended('jahez.catalog:' || $1, 0))", [tenantId]);
}

export async function moveToTrash(
  client: PoolClient, user: AuthenticatedUser, kind: TrashKind, recordId: string,
  name: string, snapshot: object, warehouseId: string | null = null,
) {
  await client.query(
    `INSERT INTO system_trash (tenant_id, kind, record_id, name, record_data, deleted_by, warehouse_id)
     VALUES ($1, $2, $3, $4, $5, $6, $7)`,
    [user.tenantId, kind, recordId, name, snapshot, user.id, warehouseId],
  );
}
