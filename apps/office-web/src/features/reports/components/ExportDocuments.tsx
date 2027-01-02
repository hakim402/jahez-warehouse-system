import { useEffect, useRef, useState, type ReactNode } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Check, Download, Eye, FileSpreadsheet, FileText, RefreshCw } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { useBlobUrl } from '../../files/use-blob-url';
import { downloadExport, exportFileName, getExportFile, useEnqueueExport, useExportHistory } from '../exports-api';
import type { ExportJob, ReportKind } from '../report-types';
import styles from './ExportDocuments.module.css';

export function useDownloadExport() {
  const [downloading, setDownloading] = useState<string>();
  const [error, setError] = useState(false);
  const active = useRef<AbortController | null>(null);
  useEffect(() => () => active.current?.abort(), []);
  async function download(job: ExportJob) {
    if (active.current) return;
    const abort = new AbortController();
    active.current = abort;
    setDownloading(job.id);
    setError(false);
    try { await downloadExport(job, abort.signal); }
    catch { if (!abort.signal.aborted) setError(true); }
    finally {
      active.current = null;
      if (!abort.signal.aborted) setDownloading(undefined);
    }
  }
  return { downloading, error, download };
}

export function VoucherFileDialog({ scope, job, reference, close }: {
  scope: WarehouseScope; job: ExportJob; reference: string; close: () => void;
}) {
  const { t } = useTranslation();
  const title = t(job.kind === 'order_expenses_pdf' ? 'orderExpenseInvoices' : job.kind === 'expense_pdf' ? 'documentExpensePdf' : job.kind === 'purchase_order_pdf' ? 'documentOrderPdf' : 'approvalVoucher') + ' · ' + reference;
  const query = useQuery({
    queryKey: scope.queryKey('export-pdf-preview', job.id), gcTime: 0, staleTime: 0,
    queryFn: ({ signal }) => getExportFile(job, signal),
  });
  const url = useBlobUrl(query.isError ? undefined : query.data);
  return <OfficeDialog title={title} onClose={close} wide className={job.kind !== 'receipt_voucher' ? styles.orderPdfDialog : undefined}>
    <div className="office-dialog-body"><QueryState query={query}>
      {url && query.data?.type === 'application/pdf' && <iframe className={styles.pdf} src={url + (job.kind !== 'receipt_voucher' ? '#view=FitH&zoom=page-width' : '')} title={title} />}
    </QueryState></div>
    <div className="office-dialog-actions">
      {url && <a className="button button-primary" href={url} download={exportFileName(job)}>
        <Download size={16} aria-hidden="true" />{t('documentDownloadPdf')}
      </a>}
    </div>
  </OfficeDialog>;
}

type ExportDocumentLayout = (parts: { details?: ReactNode; actions?: ReactNode; feedback?: ReactNode; status?: ReactNode; regenerate?: ReactNode; job?: ExportJob }) => ReactNode;

export function ExportDocument({ scope, kind, recordId, title, reference, job, loading, unavailable, reload, layout, primaryDownload, compact = false }: {
  scope: WarehouseScope; kind: Extract<ReportKind, 'approved_receipt' | 'purchase_order' | 'purchase_order_pdf' | 'expense_pdf' | 'receipt_voucher' | 'customer_delivery_excel'>;
  recordId: string; title: string; reference?: string; job?: ExportJob; loading?: boolean;
  unavailable?: boolean; reload?: () => void; layout?: ExportDocumentLayout; primaryDownload?: boolean; compact?: boolean;
}) {
  const { t } = useTranslation();
  const pdf = kind === 'receipt_voucher' || kind === 'purchase_order_pdf' || kind === 'expense_pdf';
  const customerExcel = kind === 'customer_delivery_excel';
  const downloadLabel = pdf ? 'documentDownloadPdf' : customerExcel ? 'documentDownloadCustomerExcel' : 'documentDownloadExcel';
  const generateLabel = kind === 'expense_pdf' ? 'documentGenerateExpensePdf' : kind === 'purchase_order_pdf' ? 'documentGenerateOrderPdf' : pdf ? 'documentGenerateVoucher' : customerExcel ? 'documentGenerateCustomerExcel'
    : layout && kind === 'purchase_order' ? 'reportOrderExcel' : 'reportGenerate';
  const writer = useEnqueueExport(scope);
  const download = useDownloadExport();
  const [preview, setPreview] = useState(false);
  const status = unavailable ? undefined : job?.status;
  const Icon = pdf ? FileText : FileSpreadsheet;
  const enqueue = () => writer.mutate({
    kind, filters: kind === 'expense_pdf' ? { expenseId: recordId } : kind === 'purchase_order' || kind === 'purchase_order_pdf' ? { orderId: recordId } : { receiptId: recordId },
  });
  const details = <div className={styles.heading}>
    <div className={styles.identity}>
      <span className={styles.icon} data-kind={kind}><Icon size={18} aria-hidden="true" /></span>
      <div><strong>{title}</strong>
        {reference && <span className={'secondary-line ' + styles.reference}><bdi>{reference}</bdi></span>}
      </div>
    </div>
    {status && <span className={styles.badge} data-status={status} role="status">{t('exportStatus.' + status)}</span>}
  </div>;
  const actionable = status === 'completed' || reload || !unavailable && (status === 'failed' || !job && !loading);
  const actions = actionable ? <div className={styles.actions}>
      {status === 'completed' && job && <>
        {pdf && <button type="button" className={compact ? 'button button-primary' : 'button'} onClick={() => setPreview(true)}><Eye size={16} aria-hidden="true" />{t('documentPreviewPdf')}</button>}
        <button type="button" className={primaryDownload ? 'button button-primary' : 'button'} disabled={Boolean(download.downloading)}
          onClick={() => void download.download(job)}>
          <Download size={16} aria-hidden="true" />{t(download.downloading ? 'reportDownloading' : downloadLabel)}
        </button>
      </>}
      {reload && <button type="button" className="button" onClick={reload}>{t('reportRefresh')}</button>}
      {!unavailable && (status === 'failed' || !job && !loading) && <button type="button" className="button" onClick={enqueue} disabled={writer.isPending}>
        <RefreshCw size={16} aria-hidden="true" />{t(writer.isPending ? 'reportSubmitting' : status === 'failed'
          ? kind === 'expense_pdf' ? 'documentRetryExpensePdf' : kind === 'purchase_order_pdf' ? 'documentRetryOrderPdf' : pdf ? 'documentRetryVoucher' : 'documentRetryExport' : generateLabel)}
      </button>}
    </div> : undefined;
  const feedback = <>
    {loading && !job && <span className="secondary-line" role="status">{t('loadingRecords')}</span>}
    {status === 'failed' && <p className="secondary-line">{t(kind === 'expense_pdf' ? 'documentExpensePdfFailed' : kind === 'purchase_order_pdf' ? 'documentOrderPdfFailed' : pdf ? 'documentVoucherFailed' : 'reportJobFailed')}</p>}
    {(writer.isError || download.error || unavailable) && <p className="field-error" role="alert">{t(unavailable
      ? 'loadFailed' : download.error ? 'documentDownloadError' : 'reportSubmitError')}</p>}
  </>;
  return <>
    {layout ? layout({ details, actions, feedback, status: status && <span className={styles.badge} data-status={status} role="status">
      {status === 'completed' && <Check size={12} aria-hidden="true" />}{status === 'completed' ? t(pdf ? 'documentPdfReady' : 'documentExcelReady') :
        t(pdf ? 'documentPdfLabel' : 'documentExcelLabel') + ' · ' + t('exportStatus.' + status)}
    </span>, regenerate: compact && (kind === 'purchase_order_pdf' || kind === 'expense_pdf') && status === 'completed' && <button
      type="button" className={'button ' + styles.regenerate} title={t('documentRegenerateOrderPdf')}
      aria-label={t('documentRegenerateOrderPdf')} disabled={writer.isPending} onClick={enqueue}>
      <RefreshCw size={14} aria-hidden="true" />{t('documentRegenerateOrderPdf')}
    </button>, job: unavailable ? undefined : job }) : <div className={styles.document}>{details}{actions}{feedback}</div>}
    {preview && pdf && job && status === 'completed' && <VoucherFileDialog scope={scope} job={job}
      reference={reference ?? job.fileName ?? title} close={() => setPreview(false)} />}
  </>;
}

type RecordDocumentProps = {
  scope: WarehouseScope; recordId: string; kind: 'purchase_order' | 'purchase_order_pdf' | 'expense_pdf';
  layout: ExportDocumentLayout; primaryDownload: boolean; compact?: boolean; expenseVersion?: number;
};

function RecordDocument({ scope, recordId, kind, layout, primaryDownload, compact = false, expenseVersion }: RecordDocumentProps) {
  const { t } = useTranslation();
  const jobs = useExportHistory(scope);
  const field = kind === 'expense_pdf' ? 'expenseId' : 'orderId';
  const job = jobs.isError ? undefined : jobs.data?.exports.find(item => item.kind === kind && item.filters[field] === recordId && (kind !== 'expense_pdf' || item.expenseVersion === expenseVersion && item.expensePdfLayoutVersion === 2));
  const denied = jobs.error instanceof ApiError && [401, 403, 404].includes(jobs.error.status);
  if (!scope.warehouseId) return layout({});
  return <ExportDocument scope={scope} kind={kind} recordId={recordId}
    title={t(kind === 'expense_pdf' ? 'documentExpensePdf' : kind === 'purchase_order_pdf' ? 'documentOrderPdf' : 'reportOrderExcel')} job={job}
    reference={job?.fileName ?? undefined} loading={jobs.isPending} unavailable={jobs.isError}
    reload={jobs.isError && !denied ? () => { void jobs.refetch(); } : undefined} layout={layout} primaryDownload={primaryDownload} compact={compact} />;
}

export function PurchaseOrderDocument({ orderId, pdf = false, ...props }: Omit<RecordDocumentProps, 'recordId' | 'kind'> & { orderId: string; pdf?: boolean }) {
  return <RecordDocument {...props} recordId={orderId} kind={pdf ? 'purchase_order_pdf' : 'purchase_order'} />;
}

export function ExpensePdfDocument({ expenseId, ...props }: Omit<RecordDocumentProps, 'recordId' | 'kind' | 'primaryDownload' | 'compact'> & { expenseId: string }) {
  return <RecordDocument {...props} recordId={expenseId} kind="expense_pdf" primaryDownload={false} compact />;
}
