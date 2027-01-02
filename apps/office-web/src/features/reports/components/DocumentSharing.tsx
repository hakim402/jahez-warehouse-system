import { useEffect, useRef, useState, type ReactNode } from 'react';
import { useMutation, useQuery } from '@tanstack/react-query';
import { Download, Mail, MessageCircle, Phone } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { authenticatedJson } from '../../../app/session';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { internationalNumber } from '../../../shared/phone-number';
import type { ExportJob } from '../report-types';
import { useDownloadExport } from './ExportDocuments';
import { ReceiptWhatsAppDialog, supportsPdfShare } from './ReceiptWhatsAppDialog';
import styles from './ExportDocuments.module.css';

type DeliveryStatus = {
  status: string; reason: string | null; recipient: string | null; documentStatus: string;
  transport?: 'hostinger' | 'resend' | null;
  canRecover: boolean; sendingEnabled: boolean;
};

type ManualShare = {
  status: 'not_confirmed' | 'staff_confirmed';
  recipient: string | null; documentJobId: string; documentStatus: string;
  confirmedAt: string | null; confirmedBy: string | null;
};

export function DocumentSharing({ scope, kind, recordId, reference, job, number, email, documentActions, customerDelivery = false, compact = false, initialAction }: {
  scope: WarehouseScope;
  kind: 'receipt' | 'order' | 'expense' | 'order_expenses';
  recordId: string;
  reference: string;
  job: ExportJob;
  number?: string | null;
  email?: string | null;
  documentActions?: ReactNode;
  customerDelivery?: boolean;
  compact?: boolean;
  initialAction?: 'email' | 'whatsapp';
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [open, setOpen] = useState<'whatsapp' | 'number' | 'email'>();
  const [recipient, setRecipient] = useState('');
  const [phone, setPhone] = useState('');
  const [sendInitial, setSendInitial] = useState(false);
  const download = useDownloadExport();
  const ready = job.status === 'completed';
  const recordPdf = kind === 'order' && job.kind === 'purchase_order_pdf' || kind === 'expense' && job.kind === 'expense_pdf' || kind === 'order_expenses';
  const base = '/warehouses/' + encodeURIComponent(scope.warehouseId ?? '');
  const path = kind === 'order_expenses' ? base + '/orders/' + encodeURIComponent(recordId) + '/expense-documents/' + encodeURIComponent(job.id) + '/email' : kind === 'expense' ? base + '/expenses/' + encodeURIComponent(recordId) + '/documents/' + encodeURIComponent(job.id) + '/email' : kind === 'receipt' ? base + '/receipts/' + encodeURIComponent(recordId) + '/email' :
    base + '/orders/' + encodeURIComponent(recordId) + '/workbooks/' + encodeURIComponent(job.id) + '/email';
  const query = useQuery({
    enabled: Boolean(scope.warehouseId),
    queryKey: scope.queryKey('document-email', path),
    queryFn: ({ signal }) => authenticatedJson<DeliveryStatus>(path, { signal }),
    refetchInterval: ({ state }) => state.data?.status === 'queued' ||
      (state.data?.status === 'accepted' && state.data.transport !== 'hostinger') ? 5_000 : false,
  });
  const send = useMutation({
    mutationFn: () => authenticatedJson<DeliveryStatus>(
      customerDelivery && sendInitial ? path + '/send' : path, { method: 'POST', json: { recipient } }),
    onSuccess: () => { setOpen(undefined); if (!customerDelivery) void query.refetch(); },
    onSettled: () => { if (customerDelivery) void query.refetch(); },
  });
  const manualPath = base + '/receipts/' + encodeURIComponent(recordId) + '/whatsapp/manual';
  const manual = useQuery({
    enabled: customerDelivery && Boolean(scope.warehouseId),
    queryKey: scope.queryKey('document-manual-share', job.id, job.status),
    queryFn: ({ signal }) => authenticatedJson<ManualShare>(manualPath, { signal }),
  });
  const confirm = useMutation({
    mutationFn: () => authenticatedJson<ManualShare>(manualPath, {
      method: 'POST', json: { recipient: number, confirmed: true },
    }),
    onSettled: () => { void manual.refetch(); },
  });
  const manualState = confirm.data ?? manual.data;
  const state = query.data;
  const initialSend = customerDelivery && state?.status === 'not_requested';
  const emailAction = (open === 'email' ? sendInitial : initialSend)
    ? 'documentEmailVoucher' : kind === 'receipt' ? 'documentEmailRecover' : kind === 'order_expenses' ? 'orderExpenseEmailButton' : kind === 'expense' ? 'documentEmailExpense' : 'documentEmailOrder';
  const canRequestEmail = customerDelivery ? Boolean(email) && (initialSend || state?.canRecover)
    : kind === 'receipt' ? state?.canRecover : (state?.status === 'not_requested' || recordPdf && state?.canRecover) && (recordPdf || Boolean(email));
  const canEmail = ready && state?.sendingEnabled && canRequestEmail;
  const whatsapp = number && internationalNumber.test(number) ? 'https://wa.me/' + number.slice(1) + '?' +
    new URLSearchParams({ text: t(kind === 'receipt' ? 'shareReceiptText' : kind === 'order_expenses' ? 'shareOrderExpensesText' : kind === 'expense' ? 'shareExpenseText' : 'shareOrderText', { reference }) }) : undefined;
  const canConfirm = customerDelivery && manualState?.documentJobId === job.id &&
    manualState.documentStatus === 'completed' && manualState.recipient === number && manualState.status === 'not_confirmed';
  const canOpenSharing = ready && (recordPdf || (customerDelivery ? Boolean(whatsapp) : whatsapp || kind === 'receipt' && supportsPdfShare()));
  const emailStatus = state?.status === 'accepted' && state.transport === 'hostinger'
    ? 'documentEmailHostingerAccepted' : 'documentEmail_' + state?.status;

  const openedInitially = useRef(false);
  useEffect(() => {
    if (!initialAction || openedInitially.current || !ready || !state) return;
    openedInitially.current = true;
    if (initialAction === 'email' && canEmail) { setRecipient(state.recipient ?? email ?? ''); setOpen('email'); }
    if (initialAction === 'whatsapp') { setPhone(number ?? ''); setOpen('number'); }
  }, [initialAction, ready, state, canEmail, email, number]);

  const emailSummary = <div className={styles.emailSummary}>
    <p className="secondary-line" role="status">{compact && <Mail size={13} aria-hidden="true" />} {query.isError ? t('loadFailed') :
      state ? t('documentEmailStatus', { value: t(emailStatus) }) : t('loadingRecords')}</p>
    {state && !state.sendingEnabled && <p className="secondary-line">{t('documentEmailDisabled')}</p>}
    {(state?.recipient || customerDelivery && email) && <p className="secondary-line"><bdi>{state?.recipient || email}</bdi></p>}
    {customerDelivery && !email && <p className="secondary-line">{t('documentEmailNoApprovedContact')}</p>}
    {query.isError && customerDelivery && <button type="button" className="button" onClick={() => void query.refetch()}>{t('reportRefresh')}</button>}
    {state?.reason && customerDelivery && <p className="secondary-line">{t('documentEmailReason', { reason: state.reason })}</p>}
    {state?.reason === 'missing_email' && !customerDelivery && <p className="secondary-line">{t('documentEmailMissing')}</p>}
    {state?.status === 'uncertain' && <p className="secondary-line">{t('documentEmailUncertainHelp')}</p>}
  </div>;

  return <div className={compact ? styles.compactSharing : "record-details"} data-document-kind={kind}>
    {!documentActions && emailSummary}
    <div className="workspace-actions">
      {documentActions}
      {recordPdf && ready && whatsapp ? <a className={compact ? 'button ' + styles.whatsapp : 'button'}
        href={whatsapp} target="_blank" rel="noopener noreferrer" onClick={() => void download.download(job)}>
        <MessageCircle size={16} aria-hidden="true" />{t(compact ? 'documentWhatsAppLabel' : 'shareWhatsApp')}
      </a> : (canOpenSharing || compact) && <button type="button" className={compact ? 'button ' + styles.whatsapp : 'button'} disabled={!canOpenSharing}
        title={compact && !canOpenSharing ? t('documentOrderWhatsAppUnavailable') : undefined} onClick={() => {
          if (recordPdf) { setPhone(number ?? ''); setOpen('number'); } else setOpen('whatsapp');
        }}>
        <MessageCircle size={16} aria-hidden="true" />{t(compact ? 'documentWhatsAppLabel' : whatsapp ? 'shareWhatsApp' : 'documentSharePdf')}
      </button>}
      {(canEmail || compact) && <button type="button" className="button" disabled={!canEmail}
        title={compact && !canEmail ? t('documentOrderEmailUnavailable') : undefined} onClick={() => {
        send.reset();
        setSendInitial(initialSend);
        setRecipient(customerDelivery ? email ?? '' : state?.recipient ?? email ?? '');
        setOpen('email');
      }}><Mail size={16} aria-hidden="true" />{t(compact && kind !== 'expense' && kind !== 'order_expenses' ? 'documentEmailOrderShort' : emailAction)}</button>}
    </div>

    {documentActions && emailSummary}
    {customerDelivery && <div className={styles.emailSummary}>
      {!whatsapp && <p className="secondary-line">{t('documentWhatsAppNoApprovedContact')}</p>}
      {whatsapp && <p className="secondary-line"><bdi>{number}</bdi></p>}
      {manualState && <p role="status">{t(manualState.status === 'staff_confirmed' ? 'documentWhatsAppConfirmed' : 'documentWhatsAppUnconfirmed')}</p>}
      {manualState?.confirmedAt && <p className="secondary-line">{format.dateTime(manualState.confirmedAt)} · <bdi>{manualState.confirmedBy}</bdi></p>}
      {manual.isError && <button type="button" className="button" onClick={() => void manual.refetch()}>{t('reportRefresh')}</button>}
    </div>}
    {recordPdf && download.error && <p className="field-error" role="alert">{t('documentDownloadError')}</p>}
    {open === 'number' && recordPdf && <OfficeDialog title={t('shareWhatsApp')} onClose={() => setOpen(undefined)}>
      <form onSubmit={event => {
        event.preventDefault();
        if (!internationalNumber.test(phone)) return;
        const url = 'https://wa.me/' + phone.slice(1) + '?' + new URLSearchParams({ text: t(kind === 'order_expenses' ? 'shareOrderExpensesText' : kind === 'expense' ? 'shareExpenseText' : 'shareOrderText', { reference }) });
        window.open(url, '_blank', 'noopener,noreferrer');
        void download.download(job);
        setOpen(undefined);
      }}>
        <div className="office-dialog-body">
          <LabeledField label={t('documentCustomerWhatsApp')} icon={Phone}>
            {attrs => <input {...attrs} type="tel" dir="ltr" required autoComplete="tel" maxLength={16}
              pattern={internationalNumber.source} value={phone}
              onChange={event => setPhone(event.target.value.replace(/[\s()-]/g, ''))} />}
          </LabeledField>
          <p className="secondary-line">{t('approvalNumberError')}</p>
          <p className="secondary-line">{t('documentOneOffContact')}</p>
          <p className="secondary-line">{t('shareWhatsAppHelp')}</p>
        </div>
        <div className="office-dialog-actions">
          <button type="button" className="button" onClick={() => setOpen(undefined)}>{t('cancel')}</button>
          <button type="submit" className="button button-primary">{t('documentDownloadPdfOpenWhatsApp')}</button>
        </div>
      </form>
    </OfficeDialog>}
    {open === 'whatsapp' && canOpenSharing && kind === 'receipt' && <ReceiptWhatsAppDialog
      key={job.id} scope={scope} job={job} number={number} whatsapp={whatsapp}
      manualConfirmation={customerDelivery && (canConfirm || manualState?.status === 'staff_confirmed') ? {
        pending: confirm.isPending, failed: confirm.isError && manualState?.status !== 'staff_confirmed',
        confirmed: manualState?.status === 'staff_confirmed', confirm: () => confirm.mutate(),
      } : undefined} close={() => setOpen(undefined)} />}
    {open === 'whatsapp' && ready && kind === 'order' && !recordPdf && whatsapp && <OfficeDialog title={t('shareWhatsApp')} onClose={() => setOpen(undefined)}>
      <div className="office-dialog-body">
        <p><bdi>{number}</bdi></p>
        <p className="muted-text">{t('shareWhatsAppHelp')}</p>
        {download.error && <p className="field-error" role="alert">{t('documentDownloadError')}</p>}
      </div>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={Boolean(download.downloading)} onClick={() => void download.download(job)}>
          <Download size={16} aria-hidden="true" />{t(download.downloading ? 'reportDownloading' : 'documentDownloadExcel')}
        </button>
        <a className="button button-primary" href={whatsapp} target="_blank" rel="noopener noreferrer">{t('openWhatsApp')}</a>
      </div>
    </OfficeDialog>}
    {open === 'email' && <OfficeDialog title={t(emailAction)}
      busy={send.isPending} onClose={() => setOpen(undefined)}>
      <form onSubmit={event => { event.preventDefault(); if (!send.isPending) send.mutate(); }}>
        <div className="office-dialog-body">
          <LabeledField label={t('documentEmailRecipient')} icon={Mail}>
            {attrs => <input {...attrs} type="email" dir="ltr" required maxLength={254} disabled={send.isPending}
              readOnly={customerDelivery || (kind === 'order' || kind === 'expense' || kind === 'order_expenses') && (!recordPdf || Boolean(email) || state?.status !== 'not_requested')} value={recipient} onChange={event => setRecipient(event.target.value)} />}
          </LabeledField>
          {recordPdf && !email && state?.status === 'not_requested' && <p className="secondary-line">{t('documentOneOffContact')}</p>}
          <p className="secondary-line"><bdi>{job.fileName ?? reference}</bdi></p>
          {send.isError && <p className="field-error" role="alert">{t('documentEmailRequestFailed')}</p>}
        </div>
        <div className="office-dialog-actions">
          <button type="button" className="button" disabled={send.isPending} onClick={() => setOpen(undefined)}>{t('cancel')}</button>
          <button type="submit" className="button button-primary" disabled={send.isPending || !canEmail}>{t(sendInitial ? 'documentEmailSend' : 'documentEmailQueue')}</button>
        </div>
      </form>
    </OfficeDialog>}
  </div>;
}
