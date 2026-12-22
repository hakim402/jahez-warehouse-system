import { warehouseBookmark } from '../../../../app/workspace-routes';
import { ExportLink } from '../../../reports/components/ExportLink';
import { ArrowLeft, ArrowRight, Eye, Truck, UsersRound } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router';
import { ApiError } from '../../../../api/client';
import { useRecordFormat } from '../../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../../shared/ui/DataTable';
import { DateRangeFilter } from '../../../../shared/ui/DateRangeFilter';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { ListFilter, ListFilterBar, ListSearch } from '../../../../shared/ui/ListFilterBar';
import { ClearFilters } from '../../../../shared/ui/ListControls';
import { RowMenu } from '../../../../shared/ui/RowMenu';
import { RecordState } from '../../../../shared/ui/RecordState';
import { partyName, useParties } from '../../../catalog/catalog-api';
import { formatStockCount } from '../../../stock/stock-count';
import { useDispatches, useDispatchScope, type DispatchSummary } from '../../dispatch-api';
import styles from './DispatchHistoryPage.module.css';

const noDispatches: DispatchSummary[] = [];

const dispatchPath = (id: string) => '/dispatch/' + encodeURIComponent(id);

function DispatchActions({ row, warehouseId }: { row: { original: DispatchSummary }; warehouseId?: string }) {
  const { t } = useTranslation();
  const dispatch = row.original;
  return <RowMenu id={'dispatch-actions-' + dispatch.id} label={t('recordActions', { name: dispatch.dispatchNo })}>
    <DropdownMenu.Item asChild>
      <Link className="menu-item" to={warehouseBookmark(dispatchPath(dispatch.id), warehouseId)}>
        <Eye size={16} aria-hidden="true" />{t('dispatchDetails')}
      </Link>
    </DropdownMenu.Item>
  </RowMenu>;
}

function localDateBoundary(value: string, nextDay = false) {
  if (!value) return '';
  const date = new Date(value + 'T00:00:00');
  if (!Number.isFinite(date.getTime())) return '';
  if (nextDay) date.setDate(date.getDate() + 1);
  return date.toISOString();
}

export default function DispatchHistoryPage() {
  const scope = useDispatchScope();
  return <DispatchHistory key={scope.warehouseId} scope={scope} />;
}

function DispatchHistory({ scope }: { scope: ReturnType<typeof useDispatchScope> }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [search, setSearch] = useState('');
  const [appliedSearch, setAppliedSearch] = useState('');
  const [customerId, setCustomerId] = useState('');
  const [fromDate, setFromDate] = useState('');
  const [toDate, setToDate] = useState('');
  const [page, setPage] = useState(1);
  useEffect(() => {
    const timer = window.setTimeout(() => {
      setAppliedSearch(search.trim());
      setPage(1);
    }, 180);
    return () => window.clearTimeout(timer);
  }, [search]);
  const query = useDispatches(scope, page, {
    search: appliedSearch, customerId, from: localDateBoundary(fromDate), before: localDateBoundary(toDate, true),
  });
  const rows = query.data?.dispatches ?? noDispatches;
  const parties = useParties();
  const customers = (parties.data ?? []).filter(party => party.type === 'customer')
    .map(party => ({ value: party.id, label: [partyName(party, format.language), party.shippingMark].filter(Boolean).join(' · ') }))
    .sort((left, right) => left.label.localeCompare(right.label, format.language));

  const dispatchLink = (dispatch: DispatchSummary) =>
    <Link className={'record-link ' + styles.dispatchCode} to={warehouseBookmark(dispatchPath(dispatch.id), scope.warehouseId)}><bdi>{dispatch.dispatchNo}</bdi></Link>;
  const timestamp = (dispatch: DispatchSummary) => <bdi className={styles.timestamp}><time dateTime={dispatch.dispatchedAt}>
    {format.dateTime(dispatch.dispatchedAt)}
  </time></bdi>;
  const customer = (dispatch: DispatchSummary) => <>
    <bdi>{dispatch.customerName || '—'}</bdi>
    {dispatch.customerMark && <bdi className="secondary-line">{dispatch.customerMark}</bdi>}
  </>;
  const metrics = [
    { id: 'cartons', label: 'cartons', value: (item: DispatchSummary) => formatStockCount(item.cartons, format.language) },
    { id: 'cbm', label: 'volume', value: (item: DispatchSummary) => format.volume(item.cbm) },
    { id: 'weightKg', label: 'weightKg', value: (item: DispatchSummary) => format.weight(item.weightKg) },
  ];
  const columns: RecordColumn<DispatchSummary>[] = [
    { id: 'dispatchNo', header: t('dispatchNo'), cell: ({ row }) => dispatchLink(row.original) },
    { id: 'dispatchedAt', header: t('dispatchedAt'), cell: ({ row }) => timestamp(row.original) },
    { id: 'customer', header: `${t('customer')} / ${t('shippingMark')}`, cell: ({ row }) => customer(row.original) },
    { id: 'destination', header: t('destination'), cell: ({ row }) => <bdi>{row.original.destination || '—'}</bdi> },
    ...metrics.map(({ id, label, value }): RecordColumn<DispatchSummary> => ({
      id, header: () => <span className={styles.numeric}>{t(label)}</span>,
      cell: ({ row }) => <bdi dir="ltr" className={styles.numeric}>{value(row.original)}</bdi>,
    })),
    { id: 'actions', header: t('actions'), cell: ({ row }) => <DispatchActions row={row} warehouseId={scope.warehouseId} /> },
  ];
  const cards = (records: readonly DispatchSummary[]) => <ul className={styles.cards} aria-label={t('dispatchHistory')}>
    {records.map(item => <li key={item.id}>
      <div className={styles.cardHeading}>
        <span className={styles.cardIcon}><Truck size={18} aria-hidden="true" /></span>
        <div>{dispatchLink(item)}<div>{timestamp(item)}</div></div>
        <DispatchActions row={{ original: item }} warehouseId={scope.warehouseId} />
      </div>
      <div className={styles.cardRoute}>
        <div><span className={styles.label}>{t('customer')}</span>{customer(item)}</div>
        <div><span className={styles.label}>{t('destination')}</span><bdi>{item.destination || '—'}</bdi></div>
      </div>
      <dl className={styles.cardMetrics}>{metrics.map(metric => <div key={metric.id}>
        <dt className={styles.label}>{t(metric.label)}</dt><dd><bdi dir="ltr">{metric.value(item)}</bdi></dd>
      </div>)}</dl>
    </li>)}
  </ul>;
  const hasFilters = Boolean(search.trim() || customerId || fromDate || toDate);
  const unavailable = query.error instanceof ApiError && [403, 404].includes(query.error.status);
  const clearFilters = () => {
    setSearch('');
    setAppliedSearch('');
    setPage(1);
    setCustomerId('');
    setFromDate('');
    setToDate('');
  };

  return (
    <>
      <div className="workspace-heading">
        <h1>{t('dispatchHistory')}</h1>
        {scope.warehouseId && <ExportLink kind="goods_dispatched" filters={{ from: fromDate, to: toDate, customerId }} />}
      </div>
      <section className={'surface workspace-panel ' + styles.history} aria-label={t('dispatchHistory')} aria-busy={query.isFetching}>
        {!scope.canRead || !scope.warehouseId ? (
          <RecordState state={scope.active.title === 'loadingWarehouse' ? 'loading' : 'error'}
            message={t(scope.active.message ?? scope.active.title)} action={scope.active.retry} />
        ) : <>
          <ListFilterBar>
            <ListSearch label={t('searchDispatches')} value={search} onChange={setSearch} />
            <ListFilter icon={UsersRound} label={t('customer')} value={customerId} onChange={value => { setCustomerId(value); setPage(1); }}
              options={[{ value: '', label: t('allCustomers') }, ...customers]} />
            <div className={styles.dateField}>
              <LabeledField control="custom" label={t('dispatchDate')}>{({ id }) =>
                <DateRangeFilter id={id} label={t('dispatchDate')} from={fromDate} to={toDate}
                  onFromChange={value => { setFromDate(value); setPage(1); }}
                  onToChange={value => { setToDate(value); setPage(1); }} />}
              </LabeledField>
            </div>
            {hasFilters && <ClearFilters onClear={clearFilters} />}
          </ListFilterBar>
          {query.isError ? (
            <RecordState state="error" message={unavailable ? t('dispatchUnavailable') : undefined}
              action={unavailable ? undefined : () => { void query.refetch(); }} />
          ) : !query.data ? (
            <RecordState state="loading" />
          ) : <>
            {rows.length ? (
              <div className={styles.tableWrap}><DataTable records={rows} columns={columns}
                label={t('dispatchHistory')} renderCards={cards} footer={<></>} /></div>
            ) : hasFilters ? (
              <RecordState state="noResults" action={clearFilters} />
            ) : (
              <RecordState state="empty" message={t('noDispatches')} />
            )}
            {(page > 1 || query.data.hasMore) && <div className="table-footer">
              <nav aria-label={t('pagination')} className="pagination">
                <button type="button" aria-label={t('previousPage')} disabled={page <= 1}
                  onClick={() => setPage(page - 1)}><ArrowLeft className="rtl-icon" size={14} aria-hidden="true" /></button>
                <span aria-live="polite">{t('pageNumber', { number: formatStockCount(page, format.language) })}</span>
                <button type="button" aria-label={t('nextPage')} disabled={!query.data.hasMore}
                  onClick={() => setPage(page + 1)}><ArrowRight className="rtl-icon" size={14} aria-hidden="true" /></button>
              </nav>
            </div>}
          </>}
        </>}
      </section>
    </>
  );
}
