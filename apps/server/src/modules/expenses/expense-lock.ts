import type { PoolClient } from 'pg';

// Serialize corrections with document generation/email requests without granting traders UPDATE.
export async function lockExpenseRevision(client: PoolClient, id: string, mode: 'read' | 'write') {
  const lock = mode === 'write' ? 'pg_advisory_xact_lock' : 'pg_advisory_xact_lock_shared';
  await client.query(`SELECT ${lock}(hashtextextended($1,0))`, ['jahez.expense:' + id]);
}

export async function lockOrderExpenseSets(client: PoolClient, ids: (string | null | undefined)[], mode: 'read' | 'write') {
  const lock = mode === 'write' ? 'pg_advisory_xact_lock' : 'pg_advisory_xact_lock_shared';
  for (const id of [...new Set(ids.filter((id): id is string => Boolean(id)))].sort()) {
    await client.query(`SELECT ${lock}(hashtextextended($1,0))`, ['jahez.order-expenses:' + id]);
  }
}
