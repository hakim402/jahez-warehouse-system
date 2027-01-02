import type { PoolClient } from 'pg';
import type { StorageService } from '../../platform/storage.service';
import { renderPrivatePdf } from '../../platform/private-pdf';
import { expensePdfSource } from './expense-pdf';
import { loadOrderExpenseSnapshot } from './order-expense-snapshot';

export async function renderOrderExpensePdf(client: PoolClient, storage: StorageService, warehouse: string, order: string, expected: unknown) {
  const snapshot = await loadOrderExpenseSnapshot(client, warehouse, order, expected);
  const budget = { sourceBytes: 0, files: 0 };
  let head = '', pages = '';
  for (const expense of snapshot.expenses) {
    const source = await expensePdfSource(client, storage, warehouse, expense.id, expense.version, budget);
    if (!head) head = source.slice(0, source.indexOf('<body>'));
    pages += source.slice(source.indexOf('<body>') + 6, source.lastIndexOf('</body>'));
  }
  return renderPrivatePdf(head + '<body>' + pages + '</body></html>', { validateExpenseSheets: true });
}
