import type { PoolClient } from 'pg';

export async function revokeUserSessions(client: PoolClient, tenantId: string, userId: string, keepSessionId?: string) {
  const result = await client.query(
    `UPDATE auth_sessions SET revoked_at = now()
     WHERE tenant_id = $1 AND user_id = $2 AND revoked_at IS NULL
       AND ($3::uuid IS NULL OR (id <> $3 AND expires_at > now()))`,
    [tenantId, userId, keepSessionId ?? null],
  );
  return result.rowCount ?? 0;
}

// Call with the user row already locked, before any competing login can create a session.
export async function replacePassword(client: PoolClient, tenantId: string, userId: string, passwordHash: string) {
  await client.query('UPDATE users SET password_hash = $1, version = version + 1 WHERE id = $2 AND tenant_id = $3',
    [passwordHash, userId, tenantId]);
  await revokeUserSessions(client, tenantId, userId);
}
