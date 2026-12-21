import { ListFilter as FilterIcon, Warehouse } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useWarehouseScope } from '../../../app/use-warehouse-scope';
import { useSession } from '../../../app/session';
import { ClearFilters } from '../../../shared/ui/ListControls';
import { ListFilter, ListFilterBar } from '../../../shared/ui/ListFilterBar';
import { WarehouseGate } from '../../../shared/ui/WarehouseGate';
import { QueryState } from '../../../shared/ui/QueryState';
import { ReviewTable } from './ReviewTable';
import { useDashboardReviews, useOwnerReviewWarehouses, useWarehouseReviews, type ReviewFilter, type WarehouseReview } from './review-api';
import styles from './Reviews.module.css';

const queueFilters = ['all', 'new', 'unread', 'returned', 'approved'] as const;
const ownerFilters = ['open', 'new', 'unread', 'returned', 'overdue', 'unassigned'] as const;
const moreStatuses = ['all', 'under_review', 'resolved', 'approved'] as const;

function Filters({ value, values, onChange }: { value: ReviewFilter; values: readonly ReviewFilter[];
  onChange: (value: ReviewFilter) => void }) {
  const { t } = useTranslation();
  return <div className={styles.chips} role="group" aria-label={t('reviewFilter')}>
    {values.map(item => <button type="button" className="button" aria-pressed={item === value} key={item}
      onClick={() => onChange(item)}>{t('reviewFilter_' + item)}</button>)}
  </div>;
}

export default function ReviewQueuePage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const scope = useWarehouseScope();
  return <>
    <div className="workspace-heading"><h1>{t('reviewQueue')}</h1></div>
    <section className={'surface workspace-panel ' + styles.queuePanel} aria-label={t('reviewQueue')}>
      {session?.user.role === 'owner' ? <OwnerQueue /> : <WarehouseGate scope={scope}>
        {scope.warehouseId && <TraderQueue key={scope.warehouseId} warehouseId={scope.warehouseId} />}
      </WarehouseGate>}
    </section>
  </>;
}

function TraderQueue({ warehouseId }: { warehouseId: string }) {
  const [filter, setFilter] = useState<ReviewFilter>('all');
  const list = useWarehouseReviews(warehouseId);
  const includes = (row: WarehouseReview) => filter === 'all' || filter === row.status ||
    filter === 'unread' && !row.viewedAt && row.status !== 'approved';
  return <>
    <ListFilterBar><Filters value={filter} values={queueFilters} onChange={setFilter} />
      {filter !== 'all' && <ClearFilters onClear={() => setFilter('all')} />}
    </ListFilterBar>
    <ReviewTable key={filter} list={list} mode="queue" include={includes}
      onClear={filter !== 'all' ? () => setFilter('all') : undefined} />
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
    <ListFilterBar>
      <QueryState query={assigned}><QueryState query={warehouses}>
        <ListFilter icon={Warehouse} label={t('reviewWarehouse')} value={effectiveWarehouse} onChange={setWarehouse}
          options={[{ value: '', label: t('reviewAllWarehouses') }, ...options.map(item => ({ value: item.id, label: item.name }))]} />
      </QueryState></QueryState>
      <ListFilter icon={FilterIcon} label={t('reviewMoreStatuses')} value={moreStatuses.find(item => item === filter) ?? ''}
        onChange={value => setFilter(moreStatuses.find(item => item === value) ?? 'open')}
        options={[{ value: '', label: t('reviewMoreStatuses') }, ...moreStatuses.map(item => ({ value: item, label: t('reviewFilter_' + item) }))]} />
      <Filters value={filter} values={ownerFilters} onChange={setFilter} />
      {clear && <ClearFilters onClear={clear} />}
    </ListFilterBar>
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
