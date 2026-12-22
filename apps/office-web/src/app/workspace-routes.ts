import type { To } from 'react-router';
import { catalogSections } from '../features/catalog/catalog-sections';
import { previousReviewQueuePath, reviewQueuePath } from '../features/receiving/reviews/review-paths';
import { type Workspace, startPages } from './workspace-preferences';

const scopedPages = ['/orders', '/receiving', reviewQueuePath, previousReviewQueuePath, '/inventory', '/dispatch', '/imports', '/expenses', '/reports'];
const pages = new Set(['/', '/inbox', '/settings', '/catalog', ...catalogSections.map(item => item.to), ...scopedPages]);
const id = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const details = new RegExp(`^/(orders|dispatch|receipts|imports|${reviewQueuePath.slice(1)}|${previousReviewQueuePath.slice(1)})/(${id})(/edit)?$`, 'i');

export function warehouseBookmark(path: string, warehouseId?: string) {
  return warehouseId ? path + '?' + new URLSearchParams({ warehouseId }) : path;
}

export function warehouseLanding(path: string) {
  path = path.replace(/\/$/, '') || '/';
  const record = details.exec(path);
  if (record?.[1] === 'receipts') return '/receiving';
  if (record?.[1] === previousReviewQueuePath.slice(1)) return reviewQueuePath;
  if (record) return '/' + record[1];
  return path === '/orders/new' ? '/orders' : path;
}

export function isWarehouseWorkspacePath(path: string) {
  return scopedPages.includes(warehouseLanding(path));
}

export function workspaceReturn(value: unknown, owner: boolean, workspace?: Workspace): { to: To; warehouseId?: string } {
  const start = startPages[workspace?.startPage ?? 'dashboard'].to;
  if (!value || typeof value !== 'object') return { to: start };
  const { pathname, search, hash } = value as Record<string, unknown>;
  if (typeof pathname !== 'string' || typeof search !== 'string' || typeof hash !== 'string' ||
    (search && !search.startsWith('?')) || (hash && !hash.startsWith('#'))) return { to: start };
  const path = pathname.replace(/\/$/, '') || '/';
  const record = details.exec(path);
  if (!pages.has(path) && path !== '/orders/new' &&
      !(owner && ['/trash', '/expenses/categories'].includes(path)) &&
      !(record && (!record[3] || record[1] === 'orders'))) return { to: start };
  if (path === '/' && !search && !hash) return { to: start };

  if (!isWarehouseWorkspacePath(path)) return { to: { pathname: path, search, hash } };
  const warehouses = new URLSearchParams(search).getAll('warehouseId');
  if (!warehouses.length) return { to: { pathname: path, search, hash } };
  const warehouseId = warehouses[0].toLowerCase();
  if (warehouses.length !== 1 || !workspace?.warehouses.some(warehouse => warehouse.id === warehouseId)) {
    return { to: warehouseLanding(path) };
  }
  return { to: { pathname: path, search, hash }, warehouseId };
}
