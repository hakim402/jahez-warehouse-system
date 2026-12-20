import { useEffect, useState } from 'react';
import { FileCheck2 } from 'lucide-react';
import { useMutation } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { internationalNumber } from '../../../shared/phone-number';
import { documentedReference, getApprovalConsent, saveApprovalConsent, type Consent } from './approval-api';
import type { ReceiptReview } from './review-api';
import styles from './ReceiptApproval.module.css';

export function ApprovalConsent({ review, number, customer, active, canRecord, onSaved }: {
  review: ReceiptReview; number: string; customer: string; active: boolean; canRecord: boolean; onSaved?: () => void;
}) {
  const { t } = useTranslation();
  const { id, warehouseId, receiptId } = review;
  const [checked, setChecked] = useState<{ number: string; consent: Consent | 'unavailable' }>();
  const [dialog, setDialog] = useState(false);
  const valid = internationalNumber.test(number);
  const status = valid && checked?.number === number ? checked.consent : valid ? 'checking' : 'enter_number';

  useEffect(() => {
    if (!active || !internationalNumber.test(number)) return;
    const abort = new AbortController();
    const timer = window.setTimeout(() => {
      void getApprovalConsent({ id, warehouseId, receiptId }, number, abort.signal).then(
        result => { if (!abort.signal.aborted) setChecked({ number, consent: result.consent }); },
        () => { if (!abort.signal.aborted) setChecked({ number, consent: 'unavailable' }); },
      );
    }, 350);
    return () => { window.clearTimeout(timer); abort.abort(); };
  }, [active, number, id, warehouseId, receiptId, dialog]);

  return <section className={'surface workspace-panel ' + styles.panel}>
    <div className={styles.heading}>
      <h2>{t('approvalConsent')}</h2><span data-kind={status} className={styles.pill} role="status">{t('approvalConsent_' + status)}</span>
    </div>
    <div className={styles.consentDetails}>
      <div>{valid && <strong><bdi dir="ltr">{number}</bdi></strong>}
        {(status === 'consent_missing' || status === 'consent_withdrawn') && <p className="secondary-line">{t('approvalConsentHold')}</p>}
      </div>
      {canRecord && <button type="button" className="button" disabled={!valid} onClick={() => setDialog(true)}>
        <FileCheck2 size={16} aria-hidden="true" />{t('approvalRecordConsent')}
      </button>}
    </div>
    {dialog && <ConsentDialog review={review} number={number} customer={customer} close={() => setDialog(false)}
      saved={consent => { setChecked({ number, consent }); setDialog(false); onSaved?.(); }} />}
  </section>;
}

export function ConsentDialog({ review, number, customer, close, saved }: {
  review: ReceiptReview; number: string; customer: string; close: () => void; saved: (consent: Consent) => void;
}) {
  const { t } = useTranslation();
  const [decision, setDecision] = useState<'in' | 'out'>();
  const [reference, setReference] = useState('');
  const [submitted, setSubmitted] = useState(false);
  const evidence = reference.trim();
  const valid = documentedReference(evidence);
  const save = useMutation({
    mutationFn: () => saveApprovalConsent(review, number, decision === 'in', evidence),
    onSuccess: result => saved(result.consent),
  });
  return <OfficeDialog title={t('approvalConsentTitle')} busy={save.isPending} onClose={close}>
    <form className="office-dialog-body" noValidate onSubmit={event => {
      event.preventDefault();
      event.stopPropagation();
      setSubmitted(true);
      if (decision && valid && !save.isPending) save.mutate();
    }}>
      <p><bdi>{customer}</bdi> · <bdi dir="ltr">{number}</bdi></p>
      <fieldset className={styles.choices} disabled={save.isPending}>
        <legend>{t('approvalConsentDecision')}</legend>
        <label><input type="radio" name="consent" checked={decision === 'in'} onChange={() => setDecision('in')} />{t('approvalConsent_opted_in')}</label>
        <label><input type="radio" name="consent" checked={decision === 'out'} onChange={() => setDecision('out')} />{t('approvalConsent_consent_withdrawn')}</label>
      </fieldset>
      <LabeledField label={t('approvalConsentReference')} error={submitted && !valid ? t('approvalConsentReferenceError') : undefined}>
        {attrs => <input {...attrs} value={reference} maxLength={120} disabled={save.isPending} onChange={event => setReference(event.target.value)} />}
      </LabeledField>
      <p className="secondary-line">{t('approvalConsentReferenceHelp')}</p>
      {submitted && !decision && <p className="field-error" role="alert">{t('approvalConsentChoiceRequired')}</p>}
      {save.isError && <p className="field-error" role="alert">{t('saveFailed')}</p>}
      <div className="office-dialog-actions"><button type="button" className="button" onClick={close} disabled={save.isPending}>{t('cancel')}</button>
        <button className="button button-primary" type="submit" disabled={save.isPending}>{t('approvalSaveConsent')}</button>
      </div>
    </form>
  </OfficeDialog>;
}
