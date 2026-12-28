import { useRef, useState } from 'react';
import { useMutation } from '@tanstack/react-query';
import { TriangleAlert } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { ApiError } from '../../../api/client';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { directEvidencePurposes, evidencePurposes, sendReviewCommand, type EvidencePurpose, type ReceiptReview, type ReviewIssue } from './review-api';
import styles from './ReviewDetail.module.css';

export function canChangeIssue(review: ReceiptReview, issue: ReviewIssue, action: 'return' | 'resolve') {
  return review.status !== 'approved' && (issue.status === 'new' || issue.status === 'under_review') &&
    (action !== 'return' || Boolean(review.workerId));
}

export function ReviewIssueDialog({ review, issue, receiptLineId, action, reload, onSaved, onClose }: {
  review: ReceiptReview; issue?: ReviewIssue; receiptLineId?: string; action: 'return' | 'resolve';
  reload: () => Promise<ReceiptReview>; onSaved: () => void; onClose: () => void;
}) {
  const { t } = useTranslation();
  const [note, setNote] = useState('');
  const [required, setRequired] = useState<EvidencePurpose[]>([]);
  const [base, setBase] = useState({ review, issue });
  const [noteError, setNoteError] = useState(false);
  const noteRef = useRef<HTMLTextAreaElement>(null);
  const attempt = useRef<{ fingerprint: string; id: string } | undefined>(undefined);
  const refresh = useMutation({ mutationFn: reload, onSuccess: current => {
    const next = issue && (current.issues.find(item => item.id === issue.id) ?? { ...issue, status: 'resolved' as const });
    setBase({ review: current, issue: next });
    attempt.current = undefined;
    save.reset();
  } });
  const save = useMutation({
    mutationFn: () => {
      const command = {
        expectedRevision: base.review.revision, ...(issue ? { issueId: issue.id } : { receiptLineId }), note: note.trim(),
        ...(action === 'return' && required.length ? { requiredEvidence: required } : {}),
      };
      const fingerprint = JSON.stringify(command);
      if (attempt.current?.fingerprint !== fingerprint) attempt.current = { fingerprint, id: crypto.randomUUID() };
      return sendReviewCommand(review.warehouseId, review.id, action, { ...command, clientOperationId: attempt.current.id });
    },
    onSuccess: onSaved,
  });
  const stale = save.error instanceof ApiError && save.error.details.code === 'STALE_REVIEW';
  const busy = save.isPending || refresh.isPending;
  const allowed = base.issue ? canChangeIssue(base.review, base.issue, action) :
    base.review.stockState === 'held' && Boolean(base.review.workerId) &&
    (!receiptLineId || Boolean(base.review.actualRevisions.at(-1)?.lines.some(line => line.receiptLineId === receiptLineId)));
  const purposes = review.source === 'customer_delivery'
    ? directEvidencePurposes.filter(purpose => !(receiptLineId || issue?.receiptLineId) ||
      purpose !== 'supplier_receipt' && purpose !== 'supplier_invoice') : evidencePurposes;
  const latestReply = base.review.history.filter(entry => entry.issueId === issue?.id && entry.action === 'replied').at(-1);
  const title = t(action === 'return' ? 'reviewReturnIssue' : 'reviewResolveIssue');

  function submit(event: React.FormEvent) {
    event.preventDefault();
    if (busy || stale || !allowed) return;
    if (!note.trim()) {
      setNoteError(true);
      noteRef.current?.focus();
      return;
    }
    save.mutate();
  }

  return <OfficeDialog title={title} busy={busy} onClose={onClose}>
    <form className="office-dialog-body" onSubmit={submit} noValidate>
      <p><strong>{t('reviewKind_' + (issue?.kind ?? 'manual'))}</strong></p>
      {action === 'resolve' && latestReply?.note && <div className={styles.issueSection}>
        <strong>{t('reviewAction_replied')}</strong><p className={styles.noteText}><bdi>{latestReply.note}</bdi></p>
      </div>}
      {stale && <div role="alert" className={styles.callout}>
        <TriangleAlert size={18} aria-hidden="true" />
        <div><strong>{t('reviewDraftStale')}</strong><p>{t('reviewDraftPreserved')}</p>
          <button type="button" className="button" disabled={busy} onClick={() => refresh.mutate()}>{t('reviewReloadLatest')}</button>
        </div>
      </div>}
      {refresh.isError && <p className="field-error" role="alert">{t('loadFailed')}</p>}
      {!allowed && <p role="status">{t('reviewActionUnavailable')}</p>}
      <LabeledField label={t(action === 'return' ? 'reviewQuestion' : 'resolutionNote')} error={noteError ? t('reviewNoteRequired') : undefined}>
        {attrs => <textarea {...attrs} ref={noteRef} rows={4} maxLength={2000} disabled={busy} value={note}
          onChange={event => { setNote(event.target.value); setNoteError(false); if (!stale && save.isError) save.reset(); }} />}
      </LabeledField>
      {action === 'return' && <fieldset className={styles.choices} disabled={busy}>
        <legend>{t('reviewRequestEvidence')} <small>· {t('optional')}</small></legend>
        {purposes.map(item => <label key={item}>
          <input type="checkbox" checked={base.issue?.requiredEvidence.includes(item) || required.includes(item)} disabled={base.issue?.requiredEvidence.includes(item)}
            onChange={event => setRequired(values => event.target.checked ? [...values, item] : values.filter(value => value !== item))} />
          {t('reviewEvidence_' + item)}
        </label>)}
      </fieldset>}
      {save.isError && !stale && <p role="alert" className="field-error">{
        save.error instanceof ApiError && [403, 404, 409].includes(save.error.status)
          ? t('reviewActionUnavailable') : t('reviewSaveNoteFailed')
      }</p>}
      <div className="office-dialog-actions">
        <button type="button" className="button" onClick={onClose} disabled={busy}>{t('cancel')}</button>
        <button type="submit" className="button button-primary" disabled={busy || stale || !allowed}>{save.isPending ? t('saving') : title}</button>
      </div>
    </form>
  </OfficeDialog>;
}
