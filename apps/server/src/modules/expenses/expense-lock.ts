import type { PoolClient } from 'pg';

// Serialize corrections with document generation/email requests without granting traders UPDATE.
export async function lockExpenseRevision(client: PoolClient, id: string, mode: 'read' | 'write') {
  const lock = mode === 'write' ? 'pg_advisory_xact_lock' : 'pg_advisory_xact_lock_shared';
  await client.query(`SELECT ${lock}(hashtextextended($1,0))`, ['jahez.expense:' + id]);
}
