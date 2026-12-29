import { createContext, useContext, type ReactNode, useEffect, useMemo, useRef, useState } from 'react';
import { ArrowLeft, Check, Download, Ellipsis, FileSpreadsheet, FileText, Info, ListFilter, Plus, RefreshCw } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useSearchParams } from 'react-router';
import { useTranslation } from 'react-i18next';
import { officeLanguage } from '../../../app/i18n';
import { useOfficeRecordWarehouseScope, type WarehouseScope } from '../../../app/use-warehouse-scope';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { FilterSelect } from '../../../shared/ui/FilterSelect';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { WarehouseState } from '../../../shared/ui/WarehouseState';
import { useRecordFormat } from '../../../shared/format-record';
import { partyName, useParties } from '../../catalog/catalog-api';
import { useOrders } from '../../orders/order-api';
import { ReportBuilder } from '../components/ReportBuilder';
import { useDownloadExport } from '../components/ExportDocuments';
import { useExportReceiptReferences } from '../receipt-options';
import { useEnqueueExport, useExportHistory } from '../exports-api';
import { exportStatuses, reportDefinitions, reportFilters, builderReportKinds, type ExportJob, type ReportKind } from '../report-types';
import styles from './ReportsPage.module.css';

export default function ReportsPage() {
  const { t } = useTranslation();
  const scope = useOfficeRecordWarehouseScope(true);
  const [params] = useSearchParams();
  return scope.warehouseId
    ? <ReportsWorkspace key={[...scope.queryKey('reports'), params.toString()].join('/')} scope={scope} params={params} />
    : <><div className="workspace-heading"><h1>{t('reportsExports')}</h1></div>
      <section className="surface workspace-panel"><WarehouseState active={scope.active} /></section></>;
}

function ReportsWorkspace({ scope, params }: { scope: WarehouseScope; params: URLSearchParams }) {
  const { t } = useTranslation();
  const requestedKind = params.get('kind') as ReportKind;
  const fromShortcut = builderReportKinds.some(value => value === requestedKind);
  const kind = fromShortcut ? requestedKind : 'goods_dispatched';
  const [editing, setEditing] = useState(fromShortcut);
  const [status, setStatus] = useState('');
  const [submitted, setSubmitted] = useState(false);
  const create = useRef<HTMLButtonElement>(null);
  const back = useRef<HTMLButtonElement>(null);
  function switchView(next: boolean) {
    setEditing(next);
    requestAnimationFrame(() => {
      const target = next ? back.current : create.current;
      if (target?.getClientRects().length) target.focus();
    });
  }
  return <div className={styles.workspace} data-editing={editing}>
    <div className={'workspace-heading ' + styles.heading}><h1>{t('reportsExports')}</h1>
      <button className={'button button-primary ' + styles.mobileOnly} ref={create}
        onClick={() => { setSubmitted(false); switchView(true); }}><Plus size={16} />{t('reportNew')}</button>
    </div>
    <div className={styles.layout}>
      <div className={styles.editor}>
        <div className={styles.mobileOnly}><button className={styles.back} ref={back} onClick={() => switchView(false)}>
          <ArrowLeft size={16} />{t('reportHistory')}</button><h1>{t('reportNew')}</h1></div>
        <ReportBuilder scope={scope} initialKind={kind} initialFilters={reportFilters(kind, Object.fromEntries(params))}
          onGenerated={() => { setSubmitted(true); setStatus(''); switchView(false); }} />
      </div>
      <div className={styles.historyArea}>
        {submitted && <p role="status" className={styles.mobileOnly}>{t('reportSubmitted')}</p>}
        <ExportHistory scope={scope} status={status} setStatus={setStatus} />
      </div>
    </div>
  </div>;
}

// A background history refresh must preserve the open menu and its focused trigger.
const ReportActionContext = createContext<(job: ExportJob) => ReactNode>(() => null);
function ReportActionCell({ row }: { row: { original: ExportJob } }) {
  return useContext(ReportActionContext)(row.original);
}

function ExportHistory({ scope, status, setStatus }: { scope: WarehouseScope; status: string; setStatus: (value: string) => void }) {
  const { t, i18n } = useTranslation();
  const format = useRecordFormat();
  const query = useExportHistory(scope);
  const parties = useParties();
  const orders = useOrders(scope, Boolean(query.data?.exports.some(job => job.filters.orderId)));
  const [dialog, setDialog] = useState<{ job: ExportJob; error: boolean }>();
  const [refreshed, setRefreshed] = useState(false);
  useEffect(() => {
    if (!refreshed) return;
    const timer = window.setTimeout(() => setRefreshed(false), 1500);
    return () => window.clearTimeout(timer);
  }, [refreshed]);
  const download = useDownloadExport();
  const retry = useEnqueueExport(scope);
  const receiptIds = [...new Set(query.data?.exports.flatMap(item => item.filters.receiptId ? [item.filters.receiptId] : []) ?? [])];
  const receiptNames = useExportReceiptReferences(scope, receiptIds);

  const rows = useMemo(() => query.data?.exports.filter(job => !status || job.status === status) ?? [],
    [query.data, status]);
  const language = officeLanguage(i18n.resolvedLanguage);
  const names = new Map(parties.data?.map(party => [party.id, partyName(party, language)]));
  const orderNumbers = new Map(orders.data?.map(order => [order.id, order.orderNo]));

  const reportName = (job: ExportJob) => t(reportDefinitions[job.kind]?.label ?? 'reportType');
  const identity = (job: ExportJob) => {
    const Icon = job.kind === 'receipt_voucher' ? FileText : FileSpreadsheet;
    return <strong className={styles.reportName}><Icon size={17} aria-hidden="true" />{reportName(job)}</strong>;
  };
  const filters = (job: ExportJob) => {
    const { from, to, customerId, supplierId, orderId, receiptId } = job.filters;
    const labels = [
      from && t('reportFilterValue', { label: t('fromDate'), value: format.date(from) }),
      to && t('reportFilterValue', { label: t('toDate'), value: format.date(to) }),
      customerId && t('reportFilterValue', { label: t('customer'), value: names.get(customerId) || customerId }),
      supplierId && t('reportFilterValue', { label: t('supplier'), value: names.get(supplierId) || supplierId }),
      receiptId && t('reportFilterValue', { label: t('reportReceipt'), value: receiptNames.get(receiptId) ?? '—' }),
      orderId && t('reportFilterValue', { label: t('reportOrder'), value: orderNumbers.get(orderId) || orderId }),
    ].filter(Boolean);
    return labels.length ? <div className={styles.summary}>{labels.map(label => <bdi key={label}>{label}</bdi>)}</div> : t('reportNoFilters');
  };
  const badge = (job: ExportJob) => <span className={styles.badge} data-status={job.status}>{t('exportStatus.' + job.status)}</span>;
  function primaryAction(job: ExportJob) {
    if (job.status === 'completed') return {
      Icon: Download, label: t(download.downloading === job.id ? 'reportDownloading' :
        job.kind === 'receipt_voucher' ? 'documentDownloadPdf' : 'documentDownloadExcel'),
      disabled: Boolean(download.downloading), run: () => void download.download(job),
    };
    if (job.status !== 'failed') return;
    if (job.kind === 'receipt_voucher' || job.kind === 'approved_receipt' || job.kind === 'customer_delivery_excel') return {
      Icon: RefreshCw, label: t(job.kind === 'receipt_voucher' ? 'documentRetryVoucher' : 'documentRetryExport'),
      disabled: retry.isPending, run: () => retry.mutate({ kind: job.kind, filters: job.filters }),
    };
    return { Icon: Info, label: t('reportViewError'), disabled: false, run: () => setDialog({ job, error: true }) };
  }
  function actions(job: ExportJob, card = false) {
    const action = primaryAction(job);
    const id = 'report-actions-' + job.id;
    if (card) return action && <button id={id} className={styles.cardAction} disabled={action.disabled}
      onClick={action.run}><action.Icon size={15} />{action.label}</button>;
    return <DropdownMenu.Root dir={i18n.dir()}>
      <DropdownMenu.Trigger id={id} className={'icon-button ' + styles.more} aria-label={t('reportActions', { name: reportName(job) })}>
        <Ellipsis size={18} />
      </DropdownMenu.Trigger>
      <DropdownMenu.Portal><DropdownMenu.Content align="end" sideOffset={4} collisionPadding={8} className={'menu-content ' + styles.menu}>
        {action && <DropdownMenu.Item className="menu-item" disabled={action.disabled} onSelect={action.run}>
          <action.Icon size={16} />{action.label}</DropdownMenu.Item>}
        <DropdownMenu.Item className="menu-item" onSelect={() => setDialog({ job, error: false })}>
          <Info size={16} />{t('reportDetails')}</DropdownMenu.Item>
      </DropdownMenu.Content></DropdownMenu.Portal>
    </DropdownMenu.Root>;
  }
  const columns: RecordColumn<ExportJob>[] = [
    { id: 'report', header: t('reportName'), cell: ({ row }) => identity(row.original) },
    { id: 'filters', header: t('reportFilters'), cell: ({ row }) => filters(row.original) },
    { id: 'requested', header: t('reportRequestedAt'), cell: ({ row }) => format.dateTime(row.original.createdAt) },
    { id: 'status', header: t('status'), cell: ({ row }) => badge(row.original) },
    { id: 'actions', header: t('actions'), cell: ReportActionCell },
  ];
  const cards = (items: readonly ExportJob[]) => <ul className={styles.cards} aria-label={t('reportHistory')}>
    {items.map(job => <li key={job.id}><div className={styles.cardTop}>{identity(job)}{badge(job)}</div>
      <div className={styles.cardFilters}>{filters(job)}</div>
      <div className={styles.cardFooter}><time dateTime={job.createdAt}>{format.dateTime(job.createdAt)}</time>{actions(job, true)}</div>
    </li>)}
  </ul>;
  const selected = dialog && (query.data?.exports.find(item => item.id === dialog.job.id) ?? dialog.job);
  return <section className={'surface workspace-panel ' + styles.history}>
    <div className={styles.historyHeading}>
      <h2>{t('reportHistory')}</h2>
      <div className={styles.controls}><ListFilter size={15} aria-hidden="true" />
        <FilterSelect label={t('status')} value={status} onChange={setStatus} options={[
          { value: '', label: t('allStatuses') },
          ...exportStatuses.map(value => ({ value, label: t('exportStatus.' + value) })),
        ]} />
        <button className={styles.refresh} aria-label={t('reportRefresh')} title={t('reportRefresh')} disabled={query.isFetching}
          onClick={async () => { setRefreshed(false); const result = await query.refetch(); setRefreshed(result.isSuccess); }}>
          {refreshed ? <Check size={16} /> : <RefreshCw size={16} />}
        </button>
        <span className="sr-only" role="status">{refreshed && t('reportRefreshed')}</span>
      </div>
    </div>
    {download.error && <p className={'field-error ' + styles.notice} role="alert">{t('reportDownloadError')}</p>}
    {retry.isError && <p className={'field-error ' + styles.notice} role="alert">{t('reportSubmitError')}</p>}
    <div className={styles.historyBody}><QueryState query={query}>
      {rows.length ? <ReportActionContext.Provider value={actions}><DataTable key={status} records={rows} columns={columns} renderCards={cards} label={t('reportHistory')} /></ReportActionContext.Provider> :
        <RecordState state={status ? 'noResults' : 'empty'} message={t(status ? 'noResults' : 'reportEmpty')}
          action={status ? () => setStatus('') : undefined} />}
    </QueryState></div>
    {query.data?.exports.length === 100 && <p className={'muted-text ' + styles.notice}>{t('reportHistoryLimit')}</p>}
    {dialog && selected && <OfficeDialog title={reportName(selected)} onClose={() => setDialog(undefined)}
      returnFocus={() => document.getElementById('report-actions-' + selected.id)}>
      <div className={'office-dialog-body ' + styles.details}>
        {dialog.error ? <p>{t('reportJobFailed')}</p> : <>
          {badge(selected)}{selected.fileName && <strong><bdi>{selected.fileName}</bdi></strong>}
          <div>{t('reportRequestedAt')} · {format.dateTime(selected.createdAt)}</div>
          <div>{filters(selected)}</div>
        </>}
      </div>
    </OfficeDialog>}
  </section>;
}
