import { CheckCircle2, CircleAlert } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import type { OfficeFile } from '../../files/files-api';
import type { ReceiptReview, ReviewIssue } from './review-api';
import { useRecordFormat } from '../../../shared/format-record';
import styles from './ReceiptApproval.module.css';

export function matchesIssueEvidence(file: OfficeFile, issue: ReviewIssue, purpose: string, direct = false) {
  if (direct && issue.receiptLineId) {
    return file.purpose === purpose && file.entityType === 'receipt_line' && file.entityId === issue.receiptLineId;
  }
  return file.purpose === purpose && (file.entityType === 'receipt' ||
    file.entityType === 'receipt_line' && (!issue.receiptLineId || file.entityId === issue.receiptLineId));
}

export function hasIssueEvidence(files: OfficeFile[], issue: ReviewIssue, purpose: string, direct = false) {
  return files.some(file => matchesIssueEvidence(file, issue, purpose, direct));
}

export function approvalChecks(review: ReceiptReview, files: OfficeFile[] | undefined) {
  const direct = review.source === 'customer_delivery';
  return {
    customerMissing: direct && !review.confirmedCustomerId,
    unexpected: (review.actualRevisions.at(-1)?.lines ?? []).filter(line => (line.unexpectedKind || line.deliveryGoods) &&
      (!line.productId || line.disposition !== 'accepted' || !direct && (line.totalUnits === null || line.totalUnits <= 0))),
    issues: review.issues.filter(issue => issue.status !== 'resolved'),
    evidenceReady: !review.issues.some(issue => issue.requiredEvidence.length) || files !== undefined,
    missing: files === undefined ? [] : review.issues.flatMap(issue => issue.requiredEvidence
      .filter(purpose => !hasIssueEvidence(files, issue, purpose, direct)).map(purpose => ({ issue, purpose }))),
  };
}

export function ApprovalChecks({ checks, revision, openIssue, openEvidence, deliverySummary = false, children }: {
  checks: ReturnType<typeof approvalChecks>; revision: number;
  openIssue: (id: string) => void; openEvidence: () => void; children?: React.ReactNode; deliverySummary?: boolean;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const blockers = Number(checks.customerMissing) + checks.unexpected.length + checks.issues.length +
    checks.missing.length + Number(!checks.evidenceReady);
  return <section className={deliverySummary ? styles.deliveryChecks + ' ' + styles.panel : 'surface workspace-panel ' + styles.panel}>
    <div className={styles.heading}><h2>{t('approvalChecks')}</h2>
      {deliverySummary ? <span className={styles.pill} data-kind={blockers ? 'held' : 'opted_in'}>
        {blockers ? t(blockers === 1 ? 'directOneBlocker' : 'directBlockers', { count: format.quantity(blockers) }) : t('directChecksReady')}
      </span> : <span className="secondary-line">{t('reviewRevisionNumber', { revision })}</span>}
    </div>
    {deliverySummary && <p className="secondary-line">{t('directHoldUntilApproval')} <span>{t('reviewRevisionNumber', { revision })}</span></p>}
    <ul className={styles.checks}>
      {checks.customerMissing && <li className={styles.warning}><CircleAlert size={16} aria-hidden="true" /><strong>{t('directConfirmCustomer')}</strong></li>}
      {checks.unexpected.map(line => <li className={styles.warning} key={line.receiptLineId}><CircleAlert size={16} aria-hidden="true" />
        {deliverySummary ? <div><strong>{t('directIdentifyGoods')}</strong><span className="secondary-line"><bdi>{line.observedName}</bdi></span></div> :
          <strong>{t('unexpectedApprovalBlocked')} · <bdi>{line.observedName}</bdi></strong>}</li>)}
      {checks.issues.length === 0 && <li><CheckCircle2 size={16} aria-hidden="true" /><strong>{t('approvalIssuesResolved')}</strong></li>}
      {checks.issues.map(issue => <li className={styles.warning} key={issue.id}><CircleAlert size={16} aria-hidden="true" />
        <div><strong>{t('reviewKind_' + issue.kind)}</strong>
          <button type="button" className={styles.link} onClick={() => openIssue(issue.id)}>{t('reviewOpenIssue')}</button></div>
      </li>)}
      {!checks.evidenceReady && <li className={styles.warning}><CircleAlert size={16} aria-hidden="true" /><strong>{t('approvalEvidenceUnavailable')}</strong></li>}
      {checks.evidenceReady && checks.missing.length === 0 && <li><CheckCircle2 size={16} aria-hidden="true" /><strong>{t('approvalEvidencePresent')}</strong></li>}
      {checks.missing.map(({ issue, purpose }) => <li className={styles.warning} key={issue.id + '/' + purpose}><CircleAlert size={16} aria-hidden="true" />
        <div><strong>{t('approvalEvidenceMissing', { evidence: t('reviewEvidence_' + purpose) })}</strong>
          <span className="secondary-line">{t('reviewKind_' + issue.kind)}</span>
          <button type="button" className={styles.link} onClick={openEvidence}>{t('reviewDetailEvidence')}</button></div>
      </li>)}
    </ul>
    {children && <div className={styles.action}>{children}</div>}
  </section>;
}
