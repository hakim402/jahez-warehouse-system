import { CornerUpLeft, Check } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { useRecordFormat } from '../../../shared/format-record';
import { RecordState } from '../../../shared/ui/RecordState';
import type { OfficeFile } from '../../files/files-api';
import type { ReceiptReview, ReviewHistory, ReviewIssue } from './review-api';
import { canChangeIssue } from './ReviewIssueDialog';
import { useReviewView } from './use-review-view';
import styles from './ReviewDetail.module.css';

export function ReviewIssueStatus({ issue }: { issue: ReviewIssue }) {
  const { t } = useTranslation();
  return <span className={styles.issueStatus} data-status={issue.status}>{
    t(issue.status === 'new' && issue.viewedAt ? 'reviewAction_viewed' : 'reviewStatus_' + issue.status)
  }</span>;
}

function issueNumbers(issue: ReviewIssue, format: ReturnType<typeof useRecordFormat>) {
  return [issue.expectedText ?? format.quantity(issue.expected), issue.actualText ?? format.quantity(issue.actual)];
}

export function ReviewIssues({ review, open, compact = false }: {
  review: ReceiptReview; open: (id: string) => void; compact?: boolean;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const issues = compact ? review.issues.filter(issue => issue.status !== 'resolved').slice(0, 3) : review.issues;
  return <section className={'surface workspace-panel ' + styles.panel}>
    <div className={styles.panelHeading}><h2>{t('reviewDetailIssues')}</h2>
      <span className="secondary-line">{t('reviewOpenCount', { value: format.quantity(review.issues.filter(issue => issue.status !== 'resolved').length) })}</span></div>
    {issues.length ? <ul className={styles.issueList}>{issues.map(issue => {
      const [expected, actual] = issueNumbers(issue, format);
      return <li key={issue.id}>
        <div className={styles.splitHeading}><strong>{t('reviewKind_' + issue.kind)}</strong><ReviewIssueStatus issue={issue} /></div>
        {expected !== '—' || actual !== '—' ? <p><bdi>{expected}</bdi> {t('expected')} · <bdi>{actual}</bdi> {t('actual')}</p> : null}
        {issue.workerNote && <p><bdi>{issue.workerNote}</bdi></p>}
        <button className="button" type="button" onClick={() => open(issue.id)}>{t('reviewOpenIssue')}</button>
      </li>;
    })}</ul> : <RecordState state="empty" message={t(compact ? 'reviewNoIssues' : 'noFindings')} />}
  </section>;
}

function HistoryAuthor({ review, row, userId }: { review: ReceiptReview; row: ReviewHistory; userId: string }) {
  const { t } = useTranslation();
  if (row.actorId === userId) return t('reviewYou');
  if (row.actorName) return <bdi>{row.actorName}</bdi>;
  return t(row.actorId && row.actorId === review.workerId ? 'reviewActor_worker' : 'reviewActor_reviewer');
}

export function ReviewHistoryPanel({ review, userId, compact = false, onHistory }: {
  review: ReceiptReview; userId: string; compact?: boolean; onHistory?: () => void;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const latest = [...review.history].reverse();
  const rows = compact ? latest.filter(row => row.action !== 'viewed').slice(0, 3) : latest;
  return <section className={'surface workspace-panel ' + styles.panel}>
    <div className={styles.panelHeading}><h2>{t(compact ? 'reviewRecentActivity' : 'reviewDetailHistory')}</h2>
      {onHistory && <button type="button" className="button" onClick={onHistory}>{t('reviewViewHistory')}</button>}</div>
    {rows.length ? <ol className={styles.issueList}>{rows.map(row => <li key={row.id}>
      <strong>{t('reviewAction_' + row.action)}</strong>
      {row.issueId && <span className="secondary-line">{t('reviewKind_' + (review.issues.find(issue => issue.id === row.issueId)?.kind ?? 'manual'))}</span>}
      <p className="secondary-line"><HistoryAuthor review={review} row={row} userId={userId} /> · {format.dateTime(row.createdAt)} · {t('reviewRevisionNumber', { revision: row.revision })}</p>
      {row.note && <p className={styles.noteText}><bdi>{row.note}</bdi></p>}
    </li>)}</ol> : <RecordState state="empty" />}
  </section>;
}

export function OpenReviewIssue({ review, issue, userId, canEdit, evidence, act, back }: {
  review: ReceiptReview; issue: ReviewIssue; userId: string; canEdit: boolean; evidence?: OfficeFile[];
  act: (action: 'return' | 'resolve') => void; back: () => void;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  useReviewView(review, issue);
  const [expected, actual] = issueNumbers(issue, format);
  const thread = review.history.filter(row => row.issueId === issue.id && ['returned', 'replied', 'resolved'].includes(row.action));

  return <section className={'surface workspace-panel ' + styles.panel}>
    <div className={styles.panelHeading}>
      <div><button type="button" className="button" onClick={back}>{t('reviewAllIssues')}</button>
        <h2>{t('reviewKind_' + issue.kind)}</h2></div><ReviewIssueStatus issue={issue} />
    </div>
    {(expected !== '—' || actual !== '—' || issue.workerNote) && <div className={styles.issueSection}>
      {expected !== '—' || actual !== '—' ? <strong><bdi>{expected}</bdi> {t('expected')} · <bdi>{actual}</bdi> {t('actual')}</strong> : null}
      {issue.workerNote && <p className={styles.noteText}><bdi>{issue.workerNote}</bdi></p>}
    </div>}
    <div className={styles.issueSection}><h3>{t('reviewRequestedEvidence')}</h3>
      {issue.requiredEvidence.length ? <ul>{issue.requiredEvidence.map(purpose => {
        const exists = evidence?.some(file => file.purpose === purpose &&
          (file.entityType === 'receipt' || !issue.receiptLineId || file.entityId === issue.receiptLineId));
        return <li key={purpose}>{t('reviewEvidence_' + purpose)} · {t(evidence === undefined ? 'reviewEvidenceUnknown' : exists ? 'reviewEvidenceReceived' : 'reviewEvidencePending')}</li>;
      })}</ul> : <p>{t('reviewNoEvidenceRequested')}</p>}
    </div>
    {thread.map(row => <div className={styles.issueSection} key={row.id}>
      <h3>{t('reviewAction_' + row.action)} · {t('reviewRevisionNumber', { revision: row.revision })}</h3>
      {row.note && <p className={styles.noteText}><bdi>{row.note}</bdi></p>}
      <p className="secondary-line"><HistoryAuthor review={review} row={row} userId={userId} /> · {format.dateTime(row.createdAt)}</p>
    </div>)}
    {issue.status === 'returned' && <p className={styles.notice}>{t('reviewAwaitReply')}</p>}
    {canEdit && (canChangeIssue(review, issue, 'return') || canChangeIssue(review, issue, 'resolve')) &&
      <div className={styles.issueSection + ' workspace-actions'}>
        {canChangeIssue(review, issue, 'return') && <button type="button" className="button" onClick={() => act('return')}>
          <CornerUpLeft size={16} className="rtl-icon" aria-hidden="true" />{t('reviewReturnIssue')}
        </button>}
        {canChangeIssue(review, issue, 'resolve') && <button type="button" className="button button-primary" onClick={() => act('resolve')}>
          <Check size={16} aria-hidden="true" />{t('reviewResolveIssue')}
        </button>}
      </div>}
  </section>;
}
