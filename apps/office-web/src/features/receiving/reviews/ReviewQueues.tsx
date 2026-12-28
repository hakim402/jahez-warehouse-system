import { ListFilter as FilterIcon, Warehouse } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { useWarehouseScope } from '../../../app/use-warehouse-scope';
import { useSession } from '../../../app/session';
import { ClearFilters } from '../../../shared/ui/ListControls';
import { ListFilter } from '../../../shared/ui/ListFilterBar';
import { WarehouseGate } from '../../../shared/ui/WarehouseGate';
import { QueryState } from '../../../shared/ui/QueryState';
import { ReviewTable } from './ReviewTable';
import { useDashboardReviews, useOwnerReviewWarehouses, useWarehouseReviews, type ReviewFilter, type WarehouseReview } from './review-api';
import styles from './Reviews.module.css';

const traderViews = ['all', 'new', 'returned'] as const;
const traderStatuses = ['unread', 'approved'] as const;
const ownerViews = ['open', 'unassigned', 'overdue', 'all'] as const;
const ownerStatuses = ['new', 'unread', 'under_review', 'returned', 'resolved', 'approved'] as const;

function ReviewFilters({ value, views, statuses, onChange, warehouse, onClear }: {
  value: ReviewFilter; views: readonly ReviewFilter[]; statuses: readonly ReviewFilter[];
  onChange: (filter: ReviewFilter) => void; warehouse?: ReactNode; onClear?: () => void;
}) {
  const { t } = useTranslation();
  return <div className={styles.toolbar} data-warehouse={Boolean(warehouse)}>
    <div className={styles.quickViews} role="group" aria-label={t('reviewQuickViews')}>
      {views.map(view => <button type="button" key={view} aria-pressed={value === view}
        onClick={() => onChange(view)}>{t('reviewFilter_' + view)}</button>)}
    </div>
    <div className={styles.filters}>
      {warehouse}
      <ListFilter className={styles.queueFilter} icon={FilterIcon} label={t('status')} value={statuses.includes(value) ? value : ''}
        options={[{ value: '', label: t('reviewMoreStatuses') }, ...statuses.map(status => ({ value: status, label: t('reviewFilter_' + status) }))]}
        onChange={next => onChange(statuses.find(status => status === next) ?? views[0])} />
      {onClear && <ClearFilters onClear={onClear} />}
    </div>
  </div>;
}

export default function ReviewQueuePage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const scope = useWarehouseScope();
  return <>
    <div className="workspace-heading"><h1>{t('reviewQueue')}</h1></div>
    <section className={styles.queuePanel} aria-label={t('reviewQueue')}>
      {session?.user.role === 'owner' ? <OwnerQueue /> : <WarehouseGate scope={scope}>
        {scope.warehouseId && <TraderQueue key={scope.warehouseId} warehouseId={scope.warehouseId} warehouseName={scope.active.warehouse?.name} />}
      </WarehouseGate>}
    </section>
  </>;
}

function TraderQueue({ warehouseId, warehouseName }: { warehouseId: string; warehouseName?: string }) {
  const [filter, setFilter] = useState<ReviewFilter>('all');
  const list = useWarehouseReviews(warehouseId);
  const includes = (row: WarehouseReview) => filter === 'all' || filter === row.status ||
    filter === 'unread' && !row.viewedAt && row.status !== 'approved';
  const clear = filter !== 'all' ? () => setFilter('all') : undefined;
  return <>
    <ReviewFilters value={filter} views={traderViews} statuses={traderStatuses} onChange={setFilter} onClear={clear} />
    <ReviewTable key={filter} list={list} mode="queue" include={includes} warehouseName={warehouseName} onClear={clear} />
  </>;
}

function OwnerQueue() {
  const { t } = useTranslation();
  const { assigned, warehouses, options } = useOwnerReviewWarehouses();
  const [warehouse, setWarehouse] = useState('');
  const [filter, setFilter] = useState<ReviewFilter>('open');
  const effectiveWarehouse = options.some(item => item.id === warehouse) ? warehouse : '';
  const list = useDashboardReviews(effectiveWarehouse, filter);
  const clear = filter !== 'open' || effectiveWarehouse ? () => { setFilter('open'); setWarehouse(''); } : undefined;

  return <>
    <ReviewFilters value={filter} views={ownerViews} statuses={ownerStatuses} onChange={setFilter} onClear={clear}
      warehouse={<QueryState query={assigned}><QueryState query={warehouses}>
        <ListFilter className={styles.queueFilter} icon={Warehouse} label={t('reviewWarehouse')} value={effectiveWarehouse} onChange={setWarehouse}
          options={[{ value: '', label: t('reviewAllWarehouses') }, ...options.map(item => ({ value: item.id, label: item.name }))]} />
      </QueryState></QueryState>} />
    <ReviewTable key={effectiveWarehouse + filter} list={list} mode="owner"
      onClear={clear} />
  </>;
}

export function HeldReceipts({ warehouseId }: { warehouseId: string }) {
  const { t } = useTranslation();
  const list = useWarehouseReviews(warehouseId);
  return <>
    <p className={styles.note}>{t('reviewHeldHint')}</p>
    <ReviewTable key={warehouseId} list={list} mode="held" include={item => item.stockState === 'held'} />
  </>;
}
