import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Mail, MessageCircle, Plus } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { authenticatedJson } from '../../../../app/session';
import type { WarehouseScope } from '../../../../app/use-warehouse-scope';
import { OfficeDialog } from '../../../../shared/ui/OfficeDialog';
import { ExpenseDialog } from '../../../expenses/components/ExpenseDialog';
import { createExport } from '../../../reports/exports-api';
import type { ExportJob } from '../../../reports/report-types';
import { DocumentSharing } from '../../../reports/components/DocumentSharing';
import { VoucherFileDialog } from '../../../reports/components/ExportDocuments';
import { useDownloadExport } from '../../../reports/components/ExportDocuments';
import type { FullOrder } from '../../order-api';

export function OrderExpenseActions({ scope, order, customerName, email, number, readOnly }: {
  scope: WarehouseScope; order: FullOrder; customerName: string; email?: string | null; number?: string | null; readOnly: boolean;
}) {
  const { t } = useTranslation();
  const [recording, setRecording] = useState(false);
  const [sharing, setSharing] = useState<'email' | 'whatsapp'>();
  const [job, setJob] = useState<ExportJob>();
  const [preparing, setPreparing] = useState(false);
  const [error, setError] = useState(false);
  const [preview, setPreview] = useState(false);
  const download = useDownloadExport();
  const status = useQuery({
    queryKey: scope.queryKey('order-expense-packet', job?.id), enabled: Boolean(job),
    queryFn: ({ signal }) => authenticatedJson<ExportJob>('/exports/' + encodeURIComponent(job!.id), { signal }),
    refetchInterval: query => query.state.data?.status === 'completed' || query.state.data?.status === 'failed' || query.state.error ? false : 1000,
  });
  const current = status.data ?? job;
  async function prepare(channel: 'email' | 'whatsapp') {
    if (preparing) return;
    setSharing(channel); setPreparing(true); setError(false); setJob(undefined);
    try { setJob(await createExport(scope.warehouseId!, 'order_expenses_pdf', { orderId: order.id })); }
    catch { setError(true); }
    finally { setPreparing(false); }
  }
  const trigger = () => document.getElementById(sharing === 'email' ? 'order-email-expenses' : 'order-whatsapp-expenses');
  return <>
    <button id="order-record-expense" className="button" disabled={readOnly} onClick={() => setRecording(true)}><Plus size={16} aria-hidden="true" />{t('recordExpense')}</button>
    <button id="order-email-expenses" className="button" disabled={preparing} onClick={() => void prepare('email')}><Mail size={16} aria-hidden="true" />{t('orderExpenseEmailButton')}</button>
    <button id="order-whatsapp-expenses" className="button" disabled={preparing} onClick={() => void prepare('whatsapp')}><MessageCircle size={16} aria-hidden="true" />{t('orderExpenseWhatsAppButton')}</button>
    {recording && <ExpenseDialog scope={scope} orderContext={{ id:order.id, orderNo:order.orderNo, customerId:order.customerId, customerName, currency:order.currency }}
      onClose={() => setRecording(false)} returnFocus={() => document.getElementById('order-record-expense')} />}
    {sharing && <OfficeDialog title={t('orderExpenseInvoices') + ' · ' + order.orderNo} busy={preparing} onClose={() => { setSharing(undefined); setJob(undefined); }} returnFocus={trigger} wide>
      <div className="office-dialog-body">
        <p>{t('orderExpensePacketHelp')}</p>
        {(preparing || current && !status.isError && ['queued','processing'].includes(current.status)) && <p role="status">{t('orderExpensePreparing')}</p>}
        {(error || status.isError || current?.status === 'failed') && <p className="field-error" role="alert">{t('orderExpensePacketFailed')} <button className="button" onClick={() => void prepare(sharing)}>{t('retry')}</button></p>}
        {current?.status === 'completed' && !status.isError && <>
          <p>{t('orderExpenseCount', { count:current.expenseCount ?? 0 })}</p>
          <DocumentSharing key={current.id + sharing} scope={scope} kind="order_expenses" recordId={order.id} reference={order.orderNo}
            job={current} number={number} email={email} compact initialAction={sharing} documentActions={<>
              <button className="button" onClick={() => setPreview(true)}>{t('documentPreviewPdf')}</button>
              <button className="button" disabled={Boolean(download.downloading)} onClick={() => void download.download(current)}>{t('documentDownloadPdf')}</button>
            </>} />
          {download.error && <p className="field-error" role="alert">{t('documentDownloadError')}</p>}
        </>}
      </div>
    </OfficeDialog>}
    {preview && current && <VoucherFileDialog scope={scope} job={current} reference={order.orderNo} close={() => setPreview(false)} />}
  </>;
}
