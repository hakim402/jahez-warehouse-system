import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useSession } from '../../../app/session';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { QueryState } from '../../../shared/ui/QueryState';
import { ReviewTable } from './ReviewTable';
import { useDashboardReviews, useOwnerReviewWarehouses, useWarehouseReviews, type ReviewFilter, type WarehouseReview } from './review-api';
import styles from './Reviews.module.css';

const queueFilters = ['all', 'new', 'unread', 'returned', 'approved'] as const;
const dashboardFilters = ['open', 'new', 'unread', 'returned', 'overdue', 'unassigned'] as const;
const moreStatuses = ['all', 'under_review', 'resolved', 'approved'] as const;

function Filters({ value, values, onChange }: { value: ReviewFilter; values: readonly ReviewFilter[];
  onChange: (value: ReviewFilter) => void }) {
  const { t } = useTranslation();
  return <div className={styles.chips} role="group" aria-label={t('reviewFilter')}>
    {values.map(item => <button type="button" className="button" aria-pressed={item === value} key={item}
      onClick={() => onChange(item)}>{t('reviewFilter_' + item)}</button>)}
  </div>;
}

export function WarehouseReviewQueue({ warehouseId }: { warehouseId: string }) {
  const { session } = useSession();
  const [filter, setFilter] = useState<ReviewFilter>('all');
  return <>
    <div className="table-toolbar"><Filters value={filter} values={queueFilters} onChange={setFilter} /></div>
    {session?.user.role === 'owner' ? <ScopedOwnerQueue warehouseId={warehouseId} filter={filter} clear={() => setFilter('all')} />
      : <TraderQueue warehouseId={warehouseId} filter={filter} clear={() => setFilter('all')} />}
  </>;
}

function ScopedOwnerQueue({ warehouseId, filter, clear }: { warehouseId: string; filter: ReviewFilter; clear: () => void }) {
  const list = useDashboardReviews(warehouseId, filter);
  return <ReviewTable key={warehouseId + filter} list={list} mode="queue" onClear={filter !== 'all' ? clear : undefined} />;
}

function TraderQueue({ warehouseId, filter, clear }: { warehouseId: string; filter: ReviewFilter; clear: () => void }) {
  const list = useWarehouseReviews(warehouseId);
  const includes = (row: WarehouseReview) => filter === 'all' || filter === row.status ||
    filter === 'unread' && !row.viewedAt && row.status !== 'approved';
  return <ReviewTable key={warehouseId + filter} list={list} mode="queue" include={includes}
    onClear={filter !== 'all' ? clear : undefined} />;
}

export function DashboardReviewQueue() {
  const { t } = useTranslation();
  const { assigned, warehouses, options } = useOwnerReviewWarehouses();
  const [warehouse, setWarehouse] = useState('');
  const [filter, setFilter] = useState<ReviewFilter>('open');
  const effectiveWarehouse = options.some(item => item.id === warehouse) ? warehouse : '';
  const list = useDashboardReviews(effectiveWarehouse, filter);

  return <section className="surface workspace-panel">
    <div className={styles.scope}>
      <h2>{t('reviewOwnerTab')}</h2>
      <QueryState query={assigned}><QueryState query={warehouses}>
        <FilterSelect label={t('reviewWarehouse')} value={effectiveWarehouse} onChange={setWarehouse}
          options={[{ value: '', label: t('reviewAllWarehouses') }, ...options.map(item => ({ value: item.id, label: item.name }))]} />
      </QueryState></QueryState>
    </div>
    <div className={'table-toolbar ' + styles.filters}>
      <Filters value={filter} values={dashboardFilters} onChange={setFilter} />
      <FilterSelect label={t('reviewMoreStatuses')} value={moreStatuses.find(item => item === filter) ?? ''}
        onChange={value => setFilter(moreStatuses.find(item => item === value) ?? 'open')}
        options={[{ value: '', label: t('reviewMoreStatuses') }, ...moreStatuses.map(item => ({ value: item, label: t('reviewFilter_' + item) }))]} />
    </div>
    <ReviewTable key={effectiveWarehouse + filter} list={list} mode="owner"
      onClear={filter !== 'open' || Boolean(effectiveWarehouse) ? () => { setFilter('open'); setWarehouse(''); } : undefined} />
  </section>;
}

export function HeldReceipts({ warehouseId }: { warehouseId: string }) {
  const { t } = useTranslation();
  const list = useWarehouseReviews(warehouseId);
  return <>
    <p className={styles.note}>{t('reviewHeldHint')}</p>
    <ReviewTable key={warehouseId} list={list} mode="held" include={item => item.stockState === 'held'} />
  </>;
}
