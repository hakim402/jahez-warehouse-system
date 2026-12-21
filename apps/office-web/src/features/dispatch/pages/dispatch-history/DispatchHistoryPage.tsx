import { ExportLink } from '../../../reports/components/ExportLink';
import { Eye, Truck, UsersRound } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useMemo, useState } from 'react';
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
import { formatStockCount } from '../../../stock/stock-count';
import { useDispatches, useDispatchScope, type DispatchSummary } from '../../dispatch-api';
import styles from './DispatchHistoryPage.module.css';

const noDispatches: DispatchSummary[] = [];

const dispatchPath = (id: string) => '/dispatch/' + encodeURIComponent(id);

function DispatchActions({ row }: { row: { original: DispatchSummary } }) {
  const { t } = useTranslation();
  const dispatch = row.original;
  return <RowMenu id={'dispatch-actions-' + dispatch.id} label={t('recordActions', { name: dispatch.dispatchNo })}>
    <DropdownMenu.Item asChild>
      <Link className="menu-item" to={dispatchPath(dispatch.id)}>
        <Eye size={16} aria-hidden="true" />{t('dispatchDetails')}
      </Link>
    </DropdownMenu.Item>
  </RowMenu>;
}

function localDateKey(value: string) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
}

export default function DispatchHistoryPage() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const scope = useDispatchScope();
  const query = useDispatches(scope);
  const [search, setSearch] = useState('');
  const [customerId, setCustomerId] = useState('');
  const [fromDate, setFromDate] = useState('');
  const [toDate, setToDate] = useState('');
  const rows = query.data ?? noDispatches;

  const customers = useMemo(() => Array.from(new Map(rows.map((row) => [row.customerId, row])).values())
    .map((row) => ({
      value: row.customerId,
      label: [row.customerName, row.customerMark].filter(Boolean).join(' · ') || row.customerId,
    }))
    .sort((left, right) => left.label.localeCompare(right.label, format.language)), [rows, format.language]);

  const filtered = useMemo(() => {
    const needle = search.trim().toLocaleLowerCase(format.language);
    return rows.filter((row) => {
      const matchesSearch = !needle || [row.dispatchNo, row.customerName, row.customerMark, row.destination]
        .some((value) => value?.toLocaleLowerCase(format.language).includes(needle));
      const dispatchedDate = localDateKey(row.dispatchedAt);
      return matchesSearch && (!customerId || row.customerId === customerId) &&
        (!fromDate || Boolean(dispatchedDate && dispatchedDate >= fromDate)) &&
        (!toDate || Boolean(dispatchedDate && dispatchedDate <= toDate));
    });
  }, [rows, search, customerId, fromDate, toDate, format.language]);

  const dispatchLink = (dispatch: DispatchSummary) =>
    <Link className={'record-link ' + styles.dispatchCode} to={dispatchPath(dispatch.id)}><bdi>{dispatch.dispatchNo}</bdi></Link>;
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
    { id: 'actions', header: t('actions'), cell: DispatchActions },
  ];
  const cards = (records: readonly DispatchSummary[]) => <ul className={styles.cards} aria-label={t('dispatchHistory')}>
    {records.map(item => <li key={item.id}>
      <div className={styles.cardHeading}>
        <span className={styles.cardIcon}><Truck size={18} aria-hidden="true" /></span>
        <div>{dispatchLink(item)}<div>{timestamp(item)}</div></div>
        <DispatchActions row={{ original: item }} />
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
        ) : query.isError ? (
          <RecordState state="error" message={unavailable ? t('dispatchUnavailable') : undefined}
            action={unavailable ? undefined : () => { void query.refetch(); }} />
        ) : !query.data ? (
          <RecordState state="loading" />
        ) : <>
          {query.isFetching && <span className="sr-only" role="status">{t('loadingRecords')}</span>}
          <ListFilterBar>
            <ListSearch label={t('searchDispatches')} value={search} onChange={setSearch} />
            <ListFilter icon={UsersRound} label={t('customer')} value={customerId} onChange={setCustomerId}
              options={[{ value: '', label: t('allCustomers') }, ...customers]} />
            <div className={styles.dateField}>
              <LabeledField control="custom" label={t('dispatchDate')}>{({ id }) =>
                <DateRangeFilter id={id} label={t('dispatchDate')} from={fromDate} to={toDate}
                  onFromChange={setFromDate} onToChange={setToDate} />}
              </LabeledField>
            </div>
            {hasFilters && <ClearFilters onClear={clearFilters} />}
          </ListFilterBar>
          {filtered.length ? (
            <div className={styles.tableWrap}><DataTable key={JSON.stringify([scope.warehouseId, search, customerId, fromDate, toDate])}
              records={filtered} columns={columns} label={t('dispatchHistory')} renderCards={cards} /></div>
          ) : rows.length || hasFilters ? (
            <RecordState state="noResults" action={clearFilters} />
          ) : (
            <RecordState state="empty" message={t('noDispatches')} />
          )}
          <p className={styles.limitNote}>{t('dispatchLimitNote')}</p>
        </>}
      </section>
    </>
  );
}
