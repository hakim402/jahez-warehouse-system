import { BadRequestException } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { recordAudit } from '../../platform/audit';
import type { UserRole } from '../tenancy/types';

type CompanyActor = { tenantId: string; id: string };

export async function ensureUserWarehouses(client: PoolClient, tenantId: string, ids: string[]) {
  const found = await client.query('SELECT id FROM warehouses WHERE tenant_id = $1 AND id = ANY($2::uuid[])', [tenantId, ids]);
  if (found.rowCount !== ids.length) {
    throw new BadRequestException({ code: 'INVALID_WAREHOUSE', message: 'A warehouse is not available to this owner' });
  }
}

export async function assignUserWarehouses(client: PoolClient, actor: CompanyActor, id: string, ids: string[]) {
  await client.query(`INSERT INTO memberships (tenant_id, user_id, warehouse_id, created_by)
    SELECT $1, $2, w, $4 FROM unnest($3::uuid[]) w`, [actor.tenantId, id, ids, actor.id]);
}

export async function createCompanyUser(client: PoolClient, actor: CompanyActor, account: {
  name: string; phone: string; role: UserRole; passwordHash: string; warehouseIds: string[]; verifiedEmail?: string; suggestedEmail?: string | null;
}) {
  await ensureUserWarehouses(client, actor.tenantId, account.warehouseIds);
  const isWorker = account.role === 'worker';
  const workerEmail = isWorker ? (account.suggestedEmail ?? account.verifiedEmail ?? null) : null;
  const { rows: [user] } = await client.query<{ id: string; version: number; active: boolean }>(
    `INSERT INTO users (tenant_id, name, phone, role, password_hash, created_by,
       verified_sign_in_email, suggested_sign_in_email, worker_sign_in_email)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING id, version, active`,
    [actor.tenantId, account.name, account.phone, account.role, account.passwordHash, actor.id,
      isWorker ? null : (account.verifiedEmail ?? null), isWorker ? null : (account.suggestedEmail ?? null), workerEmail],
  );
  await assignUserWarehouses(client, actor, user.id, account.warehouseIds);
  const safe = {
    ...user, name: account.name, phone: account.phone, role: account.role,
    warehouseIds: account.warehouseIds.map(id => id.toLowerCase()).sort(),
  };
  await recordAudit(client, {
    tenantId: actor.tenantId, userId: actor.id, entity: 'user', entityId: user.id, action: 'user.created',
    after: { ...safe, ...(workerEmail && { workerSignInEmailChanged: true }) },
  });
  return safe;
}
