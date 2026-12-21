import { ListFilter as FilterIcon } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Navigate, useLocation, useSearchParams } from 'react-router';
import { useWarehouseScope, type WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { DateRangeFilter } from '../../../shared/ui/DateRangeFilter';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { ClearFilters, ListTabs } from '../../../shared/ui/ListControls';
import { ListFilter, ListFilterBar, ListSearch } from '../../../shared/ui/ListFilterBar';
import { QueryState } from '../../../shared/ui/QueryState';
import { WarehouseGate } from '../../../shared/ui/WarehouseGate';
import { ExportLink } from '../../reports/components/ExportLink';
import { FindingsTable, QueueTable } from '../components/ReceivingTables';
import { useFindings, useReceivingQueue } from '../receiving-api';
import { reviewQueuePath } from '../reviews/review-paths';
import styles from './ReceivingPage.module.css';

export default function ReceivingPage() {
  const { t } = useTranslation();
  const scope = useWarehouseScope();
  const [params, setParams] = useSearchParams();
  const { hash } = useLocation();
  const queue = useReceivingQueue(scope);
  const openFindings = useFindings(scope, 'open');
  const request = params.get('tab');
  const tab = request === 'findings' ? 'findings' : 'queue';

  if (request === 'reviews') {
    const next = new URLSearchParams(params);
    next.delete('tab');
    return <Navigate to={{ pathname: reviewQueuePath, search: next.toString(), hash }} replace />;
  }

  const setTab = (value: 'queue' | 'findings') => {
    const next = new URLSearchParams(params);
    if (value === 'queue') next.delete('tab');
    else next.set('tab', value);
    setParams(next);
  };
  return <>
    <div className="workspace-heading">
      <h1>{t('receiving')}</h1>
      {scope.warehouseId && <ExportLink kind="goods_received" />}
    </div>
    <WarehouseGate scope={scope}>
      <section className={'surface workspace-panel ' + styles.workspace} aria-label={t('receiving')}>
        <ListTabs label={t('receiving')} selected={tab} onChange={setTab} items={[
          { id: 'queue', name: t('expectedDeliveries'), count: queue.data?.length },
          { id: 'findings', name: t('discrepancies'), count: openFindings.data?.length },
        ]} />
        <Deliveries key={'deliveries-' + scope.warehouseId} active={tab === 'queue'} query={queue} />
        <Discrepancies key={'findings-' + scope.warehouseId} active={tab === 'findings'} scope={scope} openFindings={openFindings} />
      </section>
    </WarehouseGate>
  </>;
}

function Deliveries({ active, query }: { active: boolean; query: ReturnType<typeof useReceivingQueue> }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [search, setSearch] = useState('');
  const [status, setStatus] = useState('');
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');
  if (!active) return null;
  const needle = search.trim().toLocaleLowerCase(format.language);
  const hasFilters = Boolean(needle || status || from || to);
  const clear = () => { setSearch(''); setStatus(''); setFrom(''); setTo(''); };
  const records = (query.data ?? []).filter(order =>
    (!status || order.status === status) && (!from || order.expectedDate && order.expectedDate >= from) &&
    (!to || order.expectedDate && order.expectedDate <= to) && (!needle ||
      [order.orderNo, order.supplier.name, order.supplier.nameCn, order.customer.name, order.customer.shippingMark]
        .some(value => value?.toLocaleLowerCase(format.language).includes(needle))));

  return <>
    <ListFilterBar>
      <ListSearch label={t('searchOrders')} value={search} onChange={setSearch} />
      <ListFilter icon={FilterIcon} label={t('status')} value={status} onChange={setStatus}
        options={[{ value: '', label: t('allStatuses') }, { value: 'ready', label: t('ready') },
          { value: 'partly_received', label: t('partly_received') }]} />
      <div className={styles.dateField}>
        <LabeledField control="custom" label={t('expectedDate')}>{({ id }) =>
          <DateRangeFilter id={id} label={t('expectedDate')} from={from} to={to} onFromChange={setFrom} onToChange={setTo} />
        }</LabeledField>
      </div>
      {hasFilters && <ClearFilters onClear={clear} />}
    </ListFilterBar>
    <QueryState query={query}>
      <QueueTable key={JSON.stringify([needle, status, from, to])} records={records} onClear={hasFilters ? clear : undefined} />
    </QueryState>
  </>;
}

function Discrepancies({ active, scope, openFindings }: { active: boolean; scope: WarehouseScope; openFindings: ReturnType<typeof useFindings> }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [search, setSearch] = useState('');
  const [status, setStatus] = useState('open');
  const resolved = useFindings(scope, 'resolved', active && status !== 'open');
  if (!active) return null;
  const needle = search.trim().toLocaleLowerCase(format.language);
  const hasFilters = Boolean(needle || status !== 'open');
  const clear = () => { setSearch(''); setStatus('open'); };
  const records = [
    ...(status !== 'resolved' ? openFindings.data ?? [] : []),
    ...(status !== 'open' ? resolved.data ?? [] : []),
  ].filter(finding => !needle || [finding.type, t(finding.type), finding.receiptId, finding.id, finding.note]
    .some(value => value?.toLocaleLowerCase(format.language).includes(needle)));
  const table = <FindingsTable key={JSON.stringify([needle, status])} records={records} onClear={hasFilters ? clear : undefined} />;

  return <>
    <ListFilterBar>
      <ListSearch label={t('searchDiscrepancies')} value={search} onChange={setSearch} />
      <ListFilter icon={FilterIcon} label={t('status')} value={status} onChange={setStatus}
        options={[{ value: 'open', label: t('open') }, { value: 'resolved', label: t('resolved') }, { value: 'all', label: t('allStatuses') }]} />
      {hasFilters && <ClearFilters onClear={clear} />}
    </ListFilterBar>
    <QueryState query={status === 'resolved' ? resolved : openFindings}>
      {status === 'all' ? <QueryState query={resolved}>{table}</QueryState> : table}
    </QueryState>
  </>;
}
