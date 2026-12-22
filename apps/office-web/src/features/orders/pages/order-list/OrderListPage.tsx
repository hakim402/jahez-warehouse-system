import { warehouseBookmark } from '../../../../app/workspace-routes';
import { ArrowDown, ArrowUp, ArrowUpDown, Eye, ListFilter as FilterIcon, Pencil, Plus, Truck } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router';
import { useRecordFormat } from '../../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../../shared/ui/DataTable';
import { DateRangeFilter } from '../../../../shared/ui/DateRangeFilter';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { ClearFilters } from '../../../../shared/ui/ListControls';
import { ListFilter, ListFilterBar, ListSearch } from '../../../../shared/ui/ListFilterBar';
import { RecordState } from '../../../../shared/ui/RecordState';
import { RowMenu } from '../../../../shared/ui/RowMenu';
import { WarehouseState } from '../../../../shared/ui/WarehouseState';
import cards from '../../../../shared/ui/RecordCards.module.css';
import { partyName, useParties } from '../../../catalog/catalog-api';
import { ExportLink } from '../../../reports/components/ExportLink';
import { OrderStatusBadge } from '../../components/OrderStatusBadge';
import { OrderAmount } from '../../components/OrderSummary';
import workspace from '../../components/OrderWorkspace.module.css';
import { orderStatuses, useOrders, useOrderScope, type OrderRow } from '../../order-api';
import styles from './OrderListPage.module.css';

const noOrders: OrderRow[] = [];
const statuses = ['all', ...orderStatuses] as const;
type FilterStatus = typeof statuses[number];

const orderPath = (id: string) => '/orders/' + encodeURIComponent(id);

export default function OrderListPage() {
  const scope = useOrderScope();
  return <OrderList key={scope.warehouseId} scope={scope} />;
}

function OrderList({ scope }: { scope: ReturnType<typeof useOrderScope> }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const orders = useOrders(scope);
  const catalog = useParties();
  const [search, setSearch] = useState('');
  const [status, setStatus] = useState<FilterStatus>('all');
  const [supplierId, setSupplierId] = useState('');
  const [fromDate, setFromDate] = useState('');
  const [toDate, setToDate] = useState('');
  const [oldestFirst, setOldestFirst] = useState(false);
  const rows = orders.data ?? noOrders;
  const parties = useMemo(() => new Map(catalog.data?.map(party => [party.id, party])), [catalog.data]);
  const filtered = useMemo(() => {
    const needle = search.trim().toLocaleLowerCase(format.language);
    return rows.filter(order => {
      const supplier = parties.get(order.supplierId);
      const customer = parties.get(order.customerId);
      const matchesSearch = !needle || [order.orderNo, supplier?.name, supplier?.nameCn,
        customer?.name, customer?.nameCn, customer?.shippingMark]
        .some(value => value?.toLocaleLowerCase(format.language).includes(needle));
      return matchesSearch && (status === 'all' || status === order.status) &&
        (!supplierId || supplierId === order.supplierId) &&
        (!fromDate || Boolean(order.orderDate && order.orderDate >= fromDate)) &&
        (!toDate || Boolean(order.orderDate && order.orderDate <= toDate));
    }).sort((left, right) => {
      if (!left.orderDate || !right.orderDate) return Number(!left.orderDate) - Number(!right.orderDate);
      return oldestFirst ? left.orderDate.localeCompare(right.orderDate) : right.orderDate.localeCompare(left.orderDate);
    });
  }, [rows, parties, search, status, supplierId, fromDate, toDate, oldestFirst, format.language]);

  const DateArrow = oldestFirst ? ArrowUp : ArrowDown;
  const title = t('purchaseOrders');
  const orderLink = (order: OrderRow) => <Link className="record-link" to={warehouseBookmark(orderPath(order.id), order.warehouseId)}><bdi>{order.orderNo}</bdi></Link>;
  const supplier = (order: OrderRow) => <bdi>{partyName(parties.get(order.supplierId), format.language) || '—'}</bdi>;
  const customer = (order: OrderRow) => {
    const party = parties.get(order.customerId);
    return <><bdi>{partyName(party, format.language) || '—'}</bdi>
      {party?.shippingMark && <bdi className="secondary-line">{party.shippingMark}</bdi>}</>;
  };
  const date = (order: OrderRow) => <bdi>{format.date(order.orderDate)}</bdi>;
  const expected = (order: OrderRow) => <bdi>{format.date(order.expectedDate)}</bdi>;
  const amount = (order: OrderRow) => <OrderAmount currency={order.currency} amount={order.totalAmount} />;
  const badge = (order: OrderRow) => <OrderStatusBadge status={order.status} />;
  const actions = (order: OrderRow) => <RowMenu id={'order-actions-' + order.id} label={t('recordActions', { name: order.orderNo })}>
    <DropdownMenu.Item asChild>
      <Link className="menu-item" to={warehouseBookmark(orderPath(order.id), order.warehouseId)}><Eye size={16} aria-hidden="true" />{t('orderDetails')}</Link>
    </DropdownMenu.Item>
    {order.status === 'draft' && order.warehouseId === scope.warehouseId && <DropdownMenu.Item asChild>
      <Link className="menu-item" to={warehouseBookmark(orderPath(order.id) + '/edit', order.warehouseId)}><Pencil size={16} aria-hidden="true" />{t('editDraft')}</Link>
    </DropdownMenu.Item>}
  </RowMenu>;
  const columns: RecordColumn<OrderRow>[] = [
    { id: 'number', header: t('orderNo'), cell: ({ row }) => orderLink(row.original) },
    { id: 'supplier', header: t('supplier'), cell: ({ row }) => supplier(row.original) },
    { id: 'customer', header: t('customer'), cell: ({ row }) => customer(row.original) },
    { id: 'date', header: () => <button type="button" className={styles.sortButton}
      aria-label={t(oldestFirst ? 'newestFirst' : 'oldestFirst')} onClick={() => setOldestFirst(current => !current)}>
      {t('orderDate')}<DateArrow size={13} aria-hidden="true" />
    </button>, cell: ({ row }) => date(row.original) },
    { id: 'expected', header: t('expectedDate'), cell: ({ row }) => expected(row.original) },
    { id: 'total', header: () => <span className="numeric-value">{t('total')}</span>,
      cell: ({ row }) => <span className="numeric-value">{amount(row.original)}</span> },
    { id: 'status', header: t('status'), cell: ({ row }) => badge(row.original) },
    { id: 'actions', header: t('actions'), cell: ({ row }) => actions(row.original) },
  ];
  const renderCards = (items: readonly OrderRow[]) => <ul className={cards.cards} aria-label={title}>
    {items.map(order => <li key={order.id}>
      <div className={cards.heading}>
        <div>{orderLink(order)}<div className={styles.cardStatus}>{badge(order)}</div></div>
        {actions(order)}
      </div>
      <dl className={cards.metadata}>
        <div><dt>{t('supplier')}</dt><dd>{supplier(order)}</dd></div>
        <div><dt>{t('customer')}</dt><dd>{customer(order)}</dd></div>
        <div><dt>{t('orderDate')}</dt><dd>{date(order)}</dd></div>
        <div><dt>{t('expectedDate')}</dt><dd>{expected(order)}</dd></div>
      </dl>
      <dl className={styles.cardTotal}><dt>{t('total')}</dt><dd>{amount(order)}</dd></dl>
    </li>)}
  </ul>;
  const statusCounts = new Map<FilterStatus, number>([['all', rows.length]]);
  for (const row of rows) statusCounts.set(row.status, (statusCounts.get(row.status) ?? 0) + 1);
  const statusOptions = statuses.map(value => ({
    value,
    label: t(value === 'all' ? 'allOrders' : value) + ' (' + format.quantity(statusCounts.get(value) ?? 0) + ')',
  }));
  const hasFilters = Boolean(search.trim() || supplierId || fromDate || toDate || status !== 'all');
  const clear = () => { setSearch(''); setStatus('all'); setSupplierId(''); setFromDate(''); setToDate(''); };

  return (
    <>
      <div className="workspace-heading">
        <h1>{title}</h1>
        {scope.warehouseId && <div className="workspace-actions">
          <ExportLink kind="order_vs_received" filters={{ from: fromDate, to: toDate, supplierId }} />
          <Link to="/orders/new" className="button button-primary">
            <Plus size={16} aria-hidden="true" />{t('newPurchaseOrder')}
          </Link>
        </div>}
      </div>
      {scope.canRead && !scope.warehouseId &&
        <p className={'surface muted-text ' + workspace.notice}>{t('warehouseRequired')}</p>}
      <section className={'surface workspace-panel ' + styles.orders} aria-label={title}>
        {!scope.canRead ? <WarehouseState active={scope.active} /> :
          orders.isError || catalog.isError ? <RecordState state="error" action={() => {
            if (orders.isError) void orders.refetch();
            if (catalog.isError) void catalog.refetch();
          }} /> : !orders.data || !catalog.data ? <RecordState state="loading" /> : <>
            <ListFilterBar>
              <ListSearch label={t('searchOrders')} value={search} onChange={setSearch} />
              <ListFilter icon={FilterIcon} label={t('status')} value={status} options={statusOptions}
                onChange={value => setStatus(statuses.find(item => item === value) ?? 'all')} />
              <ListFilter icon={Truck} label={t('supplier')} value={supplierId} onChange={setSupplierId}
                options={[{ value: '', label: t('allSuppliers') }, ...catalog.data
                  .filter(party => party.type === 'supplier')
                  .map(party => ({ value: party.id, label: partyName(party, format.language) }))
                  .sort((left, right) => left.label.localeCompare(right.label, format.language))]} />
              <div className={styles.dateField}>
                <LabeledField control="custom" label={t('orderDate')}>{({ id }) =>
                  <DateRangeFilter id={id} label={t('orderDate')} from={fromDate} to={toDate}
                    onFromChange={setFromDate} onToChange={setToDate} />
                }</LabeledField>
              </div>
              <div className={styles.cardSort}>
                <ListFilter icon={ArrowUpDown} label={t('sortOrders')} value={oldestFirst ? 'oldest' : 'newest'}
                  options={[{ value: 'newest', label: t('newestFirst') }, { value: 'oldest', label: t('oldestFirst') }]}
                  onChange={value => setOldestFirst(value === 'oldest')} />
              </div>
              {hasFilters && <ClearFilters onClear={clear} />}
            </ListFilterBar>
            {filtered.length ? <DataTable key={JSON.stringify([search, status, supplierId, fromDate, toDate, oldestFirst])}
              records={filtered} columns={columns} label={title} renderCards={renderCards} /> :
              hasFilters ? <RecordState state="noResults" action={clear} /> :
                <RecordState state="empty" message={t('noOrders')} />}
          </>}
      </section>
    </>
  );
}
