import { useRef, useState } from 'react';
import { useMutation } from '@tanstack/react-query';
import { ClipboardCheck, FileCheck2, RefreshCw } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { useSession } from '../../../app/session';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { RecordState } from '../../../shared/ui/RecordState';
import { ConsentDialog } from './ApprovalConsent';
import { documentedReference, recoverWhatsApp, type DeliveryStatus } from './approval-api';
import type { ReceiptReview } from './review-api';
import styles from './ReceiptApproval.module.css';

export function WhatsAppDelivery({ review, customer, number, receiptNo, query, update }: {
  review: ReceiptReview; customer: string; number: string; receiptNo: string;
  query: { data: DeliveryStatus | undefined; isError: boolean; refetch: () => Promise<unknown> };
  update: (status: DeliveryStatus) => void;
}) {
  const { t } = useTranslation();
  const { session } = useSession();
  const [dialog, setDialog] = useState<'consent' | 'reconcile'>();
  const recovery = useMutation({
    mutationFn: (command: Parameters<typeof recoverWhatsApp>[1]) => recoverWhatsApp(review, command),
    onSuccess: result => { update(result); setDialog(undefined); },
    onError: () => { void query.refetch(); },
  });
  const data = query.isError ? undefined : query.data;
  const office = session?.user.role === 'owner' || session?.user.role === 'trader';
  const owner = session?.user.role === 'owner';
  const uncertain = data?.status === 'uncertain';
  const canRetry = data && (data.status === 'held' || data.status === 'failed') && data.sendingEnabled &&
    data.voucherStatus === 'completed' && data.consent === 'opted_in' && data.reason !== 'warehouse_inactive';
  const status = data?.hold ? 'held' : data?.status ?? (query.isError ? 'unavailable' : 'loading');
  const reason = data?.hold ?? data?.reason;
  const submitting = useRef(false);
  function recover(command: Parameters<typeof recoverWhatsApp>[1]) {
    if (submitting.current) return;
    submitting.current = true;
    recovery.mutate(command, { onSettled: () => { submitting.current = false; } });
  }

  return <section className={'surface workspace-panel ' + styles.panel}>
    <div className={styles.heading}><h2>{t('documentWhatsApp')}</h2>
      <span className={styles.pill} data-kind={status} role="status">{t('approvalDelivery_' + status)}</span>
    </div>
    {query.isError && <RecordState state="error" action={() => { void query.refetch(); }} />}
    {data && <>
      <dl className={'record-details ' + styles.details}>
        <div><dt>{t('documentCurrentConsent')}</dt><dd>{t('approvalConsent_' + data.consent)}</dd></div>
        <div><dt>{t('documentSending')}</dt><dd>{t(data.sendingEnabled ? 'documentEnabled' : 'documentDisabled')}</dd></div>
        {reason && !uncertain && <div><dt>{t(data.status === 'failed' ? 'documentFailureReason' : 'documentHoldReason')}</dt>
          <dd>{t('approvalReason_' + reason, { defaultValue: t('documentReasonUnknown') })}</dd></div>}
      </dl>
      {uncertain && <p className={styles.alert}>{t('documentPendingReconcile')}</p>}
      {data.status === 'accepted' && <p className="secondary-line">{t('documentAwaitDelivery')}</p>}
      {data.status === 'held' && data.voucherStatus !== 'completed' && <p className="secondary-line">{t('documentVoucherRequired')}</p>}
      <div className="workspace-actions">
        {office && canRetry && <button type="button" className="button button-primary" disabled={recovery.isPending}
          onClick={() => recover({ action: 'retry' })}>
          <RefreshCw size={16} aria-hidden="true" />{t('documentRetryWhatsApp')}
        </button>}
        {owner && uncertain && <button type="button" className="button" disabled={recovery.isPending}
          onClick={() => { recovery.reset(); setDialog('reconcile'); }}>
          <ClipboardCheck size={16} aria-hidden="true" />{t('documentReconcileTitle')}
        </button>}
        {office && <button type="button" className="button" disabled={recovery.isPending}
          onClick={() => { recovery.reset(); setDialog('consent'); }}>
          <FileCheck2 size={16} aria-hidden="true" />{t('approvalRecordConsent')}
        </button>}
      </div>
    </>}
    {recovery.isError && !dialog && <p role="alert" className="field-error">{t('documentRecoveryError')}</p>}
    {office && dialog === 'consent' && <ConsentDialog review={review} number={number} customer={customer} close={() => setDialog(undefined)}
      saved={consent => {
        setDialog(undefined);
        if (data) update({ ...data, consent });
        void query.refetch();
      }} />}
    {owner && dialog === 'reconcile' && <ReconcileDialog receiptNo={receiptNo} busy={recovery.isPending}
      stale={!uncertain} error={recovery.isError} close={() => setDialog(undefined)}
      record={evidenceRef => recover({ action: 'reconcile_not_accepted', evidenceRef })} />}
  </section>;
}

function ReconcileDialog({ receiptNo, busy, stale, error, close, record }: {
  receiptNo: string; busy: boolean; stale: boolean; error: boolean; close: () => void; record: (reference: string) => void;
}) {
  const { t } = useTranslation();
  const [reference, setReference] = useState('');
  const [checked, setChecked] = useState(false);
  const valid = documentedReference(reference.trim());
  return <OfficeDialog title={t('documentReconcileTitle')} busy={busy} onClose={close}>
    <form className="office-dialog-body" noValidate onSubmit={event => {
      event.preventDefault();
      setChecked(true);
      if (valid && !busy && !stale) record(reference.trim());
    }}>
      <p><bdi>{receiptNo}</bdi> · WhatsApp</p>
      <p className={styles.alert}>{t('documentReconcileHelp')}</p>
      <LabeledField label={t('documentProviderReference')} error={checked && !valid ? t('approvalConsentReferenceError') : undefined}>
        {attributes => <input {...attributes} maxLength={120} disabled={busy} value={reference} onChange={event => setReference(event.target.value)} />}
      </LabeledField>
      {(error || stale) && <p role="alert" className="field-error">{t('documentRecoveryError')}</p>}
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={busy} onClick={close}>{t('cancel')}</button>
        <button type="submit" className="button button-primary" disabled={busy || stale}>{t('documentRecordNonacceptance')}</button>
      </div>
    </form>
  </OfficeDialog>;
}
