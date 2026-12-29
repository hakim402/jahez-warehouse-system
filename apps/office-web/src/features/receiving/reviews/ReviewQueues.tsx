import { ListFilter as FilterIcon, Package, Warehouse } from 'lucide-react';
import { useState, type ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import { useWarehouseScope } from '../../../app/use-warehouse-scope';
import { useSession } from '../../../app/session';
import { ClearFilters } from '../../../shared/ui/ListControls';
import { ListFilter } from '../../../shared/ui/ListFilterBar';
import { WarehouseGate } from '../../../shared/ui/WarehouseGate';
import { QueryState } from '../../../shared/ui/QueryState';
import { ReviewTable } from './ReviewTable';
import { useDashboardReviews, useOwnerReviewWarehouses, useWarehouseReviews, type ReviewFilter, type ReviewSourceFilter, type WarehouseReview } from './review-api';
import styles from './Reviews.module.css';

const traderViews = ['all', 'new', 'returned'] as const;
const traderStatuses = ['unread', 'approved'] as const;
const ownerViews = ['open', 'unassigned', 'overdue', 'all'] as const;
const ownerStatuses = ['new', 'unread', 'under_review', 'returned', 'resolved', 'approved'] as const;

function ReviewFilters({ value, views, statuses, onChange, source, onSourceChange, warehouse, onClear }: {
  value: ReviewFilter; views: readonly ReviewFilter[]; statuses: readonly ReviewFilter[];
  source: ReviewSourceFilter; onSourceChange: (source: ReviewSourceFilter) => void;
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
      <ListFilter className={styles.queueFilter} icon={Package} label={t('reviewDeliveryType')} value={source}
        options={[
          { value: '', label: t('reviewDeliveryAll') },
          { value: 'customer_delivery', label: t('reviewDeliveryCustomer') },
          { value: 'purchase_order', label: t('reviewDeliveryPurchase') },
        ]}
        onChange={next => onSourceChange(next === 'customer_delivery' || next === 'purchase_order' ? next : '')} />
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
  const [source, setSource] = useState<ReviewSourceFilter>('');
  const list = useWarehouseReviews(warehouseId, source);
  const includes = (row: WarehouseReview) => filter === 'all' || filter === row.status ||
    filter === 'unread' && !row.viewedAt && row.status !== 'approved';
  const clear = filter !== 'all' || source ? () => { setFilter('all'); setSource(''); } : undefined;
  return <>
    <ReviewFilters value={filter} views={traderViews} statuses={traderStatuses} source={source} onSourceChange={setSource} onChange={setFilter} onClear={clear} />
    <ReviewTable key={filter + source} list={list} mode="queue" include={includes} warehouseName={warehouseName} onClear={clear} />
  </>;
}

function OwnerQueue() {
  const { t } = useTranslation();
  const { assigned, warehouses, options } = useOwnerReviewWarehouses();
  const [warehouse, setWarehouse] = useState('');
  const [filter, setFilter] = useState<ReviewFilter>('open');
  const [source, setSource] = useState<ReviewSourceFilter>('');
  const effectiveWarehouse = options.some(item => item.id === warehouse) ? warehouse : '';
  const list = useDashboardReviews(effectiveWarehouse, filter, source);
  const clear = filter !== 'open' || effectiveWarehouse || source ? () => { setFilter('open'); setWarehouse(''); setSource(''); } : undefined;

  return <>
    <ReviewFilters value={filter} views={ownerViews} statuses={ownerStatuses} source={source} onSourceChange={setSource} onChange={setFilter} onClear={clear}
      warehouse={<QueryState query={assigned}><QueryState query={warehouses}>
        <ListFilter className={styles.queueFilter} icon={Warehouse} label={t('reviewWarehouse')} value={effectiveWarehouse} onChange={setWarehouse}
          options={[{ value: '', label: t('reviewAllWarehouses') }, ...options.map(item => ({ value: item.id, label: item.name }))]} />
      </QueryState></QueryState>} />
    <ReviewTable key={effectiveWarehouse + filter + source} list={list} mode="owner"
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
