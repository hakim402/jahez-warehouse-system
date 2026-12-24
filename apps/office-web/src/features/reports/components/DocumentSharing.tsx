import { useState, type ReactNode } from 'react';
import { useMutation, useQuery } from '@tanstack/react-query';
import { Download, Mail, MessageCircle } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { authenticatedJson } from '../../../app/session';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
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

export function DocumentSharing({ scope, kind, recordId, reference, job, number, email, documentActions }: {
  scope: WarehouseScope;
  kind: 'receipt' | 'order';
  recordId: string;
  reference: string;
  job: ExportJob;
  number?: string | null;
  email?: string | null;
  documentActions?: ReactNode;
}) {
  const { t } = useTranslation();
  const [open, setOpen] = useState<'whatsapp' | 'email'>();
  const [recipient, setRecipient] = useState('');
  const download = useDownloadExport();
  const ready = job.status === 'completed';
  const base = '/warehouses/' + encodeURIComponent(scope.warehouseId ?? '');
  const path = kind === 'receipt' ? base + '/receipts/' + encodeURIComponent(recordId) + '/email' :
    base + '/orders/' + encodeURIComponent(recordId) + '/workbooks/' + encodeURIComponent(job.id) + '/email';
  const query = useQuery({
    enabled: Boolean(scope.warehouseId),
    queryKey: scope.queryKey('document-email', path),
    queryFn: ({ signal }) => authenticatedJson<DeliveryStatus>(path, { signal }),
    refetchInterval: ({ state }) => state.data?.status === 'queued' ||
      (state.data?.status === 'accepted' && state.data.transport !== 'hostinger') ? 5_000 : false,
  });
  const send = useMutation({
    mutationFn: () => authenticatedJson<DeliveryStatus>(path, { method: 'POST', json: { recipient } }),
    onSuccess: () => { setOpen(undefined); void query.refetch(); },
  });
  const state = query.data;
  const canEmail = ready && state?.sendingEnabled && (kind === 'receipt' ? state.canRecover :
    state.status === 'not_requested' && Boolean(email));
  const whatsapp = number && internationalNumber.test(number) ? 'https://wa.me/' + number.slice(1) + '?' +
    new URLSearchParams({ text: t(kind === 'receipt' ? 'shareReceiptText' : 'shareOrderText', { reference }) }) : undefined;
  const canOpenSharing = ready && (whatsapp || kind === 'receipt' && supportsPdfShare());
  const emailStatus = state?.status === 'accepted' && state.transport === 'hostinger'
    ? 'documentEmailHostingerAccepted' : 'documentEmail_' + state?.status;

  const emailSummary = <div className={styles.emailSummary}>
    <p className="secondary-line" role="status">{query.isError ? t('loadFailed') :
      state ? t('documentEmailStatus', { value: t(emailStatus) }) : t('loadingRecords')}</p>
    {state && !state.sendingEnabled && <p className="secondary-line">{t('documentEmailDisabled')}</p>}
    {state?.recipient && <p className="secondary-line"><bdi>{state.recipient}</bdi></p>}
    {state?.reason === 'missing_email' && <p className="secondary-line">{t('documentEmailMissing')}</p>}
    {state?.status === 'uncertain' && <p className="secondary-line">{t('documentEmailUncertainHelp')}</p>}
  </div>;

  return <div className="record-details">
    {!documentActions && emailSummary}
    <div className="workspace-actions">
      {documentActions}
      {canOpenSharing && <button type="button" className="button" onClick={() => setOpen('whatsapp')}>
        <MessageCircle size={16} aria-hidden="true" />{t(whatsapp ? 'shareWhatsApp' : 'documentSharePdf')}
      </button>}
      {canEmail && <button type="button" className="button" onClick={() => {
        send.reset(); setRecipient(state.recipient ?? email ?? ''); setOpen('email');
      }}><Mail size={16} aria-hidden="true" />{t(kind === 'receipt' ? 'documentEmailRecover' : 'documentEmailOrder')}</button>}
    </div>

    {documentActions && emailSummary}
    {open === 'whatsapp' && canOpenSharing && kind === 'receipt' && <ReceiptWhatsAppDialog
      key={job.id} scope={scope} job={job} number={number} whatsapp={whatsapp} close={() => setOpen(undefined)} />}
    {open === 'whatsapp' && ready && kind === 'order' && whatsapp && <OfficeDialog title={t('shareWhatsApp')} onClose={() => setOpen(undefined)}>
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
    {open === 'email' && <OfficeDialog title={t(kind === 'receipt' ? 'documentEmailRecover' : 'documentEmailOrder')}
      busy={send.isPending} onClose={() => setOpen(undefined)}>
      <form onSubmit={event => { event.preventDefault(); if (!send.isPending) send.mutate(); }}>
        <div className="office-dialog-body">
          <LabeledField label={t('documentEmailRecipient')} icon={Mail}>
            {attrs => <input {...attrs} type="email" dir="ltr" required maxLength={254} disabled={send.isPending}
              readOnly={kind === 'order'} value={recipient} onChange={event => setRecipient(event.target.value)} />}
          </LabeledField>
          <p className="secondary-line"><bdi>{job.fileName ?? reference}</bdi></p>
          {send.isError && <p className="field-error" role="alert">{t('documentEmailRequestFailed')}</p>}
        </div>
        <div className="office-dialog-actions">
          <button type="button" className="button" disabled={send.isPending} onClick={() => setOpen(undefined)}>{t('cancel')}</button>
          <button type="submit" className="button button-primary" disabled={send.isPending}>{t('documentEmailQueue')}</button>
        </div>
      </form>
    </OfficeDialog>}
  </div>;
}
