import { ForbiddenException } from '@nestjs/common';
import type { PoolClient } from 'pg';
import { DatabaseService } from '../../platform/database.service';
import { AuthenticatedUser, isOfficeRole } from '../tenancy/types';

interface AccountRow {
  active: boolean;
  role: string;
  password_hash: string | null;
  phone: string;
  verified_sign_in_email: string | null;
  suggested_sign_in_email: string | null;
}

async function lockAccount(client: PoolClient, tenantId: string, id: string) {
  const { rows: [account] } = await client.query<AccountRow>(
    `SELECT role, active, password_hash, phone, verified_sign_in_email, suggested_sign_in_email
     FROM users WHERE id = $1 AND tenant_id = $2 FOR UPDATE`, [id, tenantId],
  );
  if (account?.active) return account;
}

export async function lockOfficeAccount(client: PoolClient, tenantId: string, id: string) {
  const account = await lockAccount(client, tenantId, id);
  if (account && isOfficeRole(account.role)) return account;
}

export function withLockedOfficeAccount<T>(
  database: DatabaseService,
  user: AuthenticatedUser,
  action: (client: PoolClient, account: AccountRow) => Promise<T>,
) {
  return withLockedAccount(database, user, isOfficeRole, action);
}

export function withLockedWorkerAccount<T>(
  database: DatabaseService,
  user: AuthenticatedUser,
  action: (client: PoolClient, account: AccountRow) => Promise<T>,
) {
  return withLockedAccount(database, user, role => role === 'worker', action);
}

function withLockedAccount<T>(
  database: DatabaseService,
  user: AuthenticatedUser,
  eligible: (role: string) => boolean,
  action: (client: PoolClient, account: AccountRow) => Promise<T>,
) {
  if (!eligible(user.role)) throw new ForbiddenException();
  return database.withTenant(user.tenantId, user.id, async (client) => {
    const account = await lockAccount(client, user.tenantId, user.id);
    if (!account || !eligible(account.role)) throw new ForbiddenException();
    const session = await client.query(
      `SELECT 1 FROM auth_sessions WHERE id = $1 AND user_id = $2 AND tenant_id = $3
       AND revoked_at IS NULL AND expires_at > now() FOR UPDATE`, [user.sessionId, user.id, user.tenantId],
    );
    if (!session.rowCount) throw new ForbiddenException();
    return action(client, account);
  });
}

export async function auditOfficeAccount(client: PoolClient, user: Pick<AuthenticatedUser, 'id' | 'tenantId'>, action: string) {
  await client.query(
    "INSERT INTO audit_events (tenant_id, user_id, entity, entity_id, action) VALUES ($1, $2, 'user', $2, $3)",
    [user.tenantId, user.id, action],
  );
}
