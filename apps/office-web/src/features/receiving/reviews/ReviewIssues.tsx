import { ArrowRight, Boxes, Check, ClipboardList, CornerUpLeft, Eye, MessageCircle } from 'lucide-react';
import { useState } from 'react';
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

export function ReviewIssues({ review, userId, open, compact = false, onIssues }: {
  review: ReceiptReview; userId: string; open: (id: string) => void; compact?: boolean; onIssues?: () => void;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const openIssues = review.issues.filter(issue => issue.status !== 'resolved');
  const issues = compact ? openIssues.slice(0, 3) : review.issues;
  const resolutions = new Map(review.history.filter(row => row.action === 'resolved').map(row => [row.issueId, row]));
  return <section className={compact ? styles.panel + ' ' + styles.summary : styles.issueWorkspace}>
    <div className={compact ? styles.panelHeading : styles.panel + ' ' + styles.panelHeading}>
      <div><h2>{t('reviewDetailIssues')}</h2>
        <p className={styles.muted}>{t('reviewResolvedCount', { value: format.quantity(review.issues.length - openIssues.length) })}</p></div>
      <span className={styles.issueStatus} data-status={openIssues.length ? 'returned' : 'resolved'}>
        {t('reviewOpenCount', { value: format.quantity(openIssues.length) })}
      </span>
    </div>
    {issues.length > 0 && <ul className={compact ? styles.compactIssues : styles.issueCards}>{issues.map(issue => {
      const [expected, actual] = issueNumbers(issue, format);
      const resolved = issue.status === 'resolved' ? resolutions.get(issue.id) : undefined;
      return <li key={issue.id} className={compact ? undefined : styles.panel + ' ' + styles.issueCard}>
        {!compact && <span className={styles.itemIcon}><Boxes size={17} aria-hidden="true" /></span>}
        <div className={styles.issueContent}>
          <h3>{t('reviewKind_' + issue.kind)}</h3>
          {!compact && (expected !== '—' || actual !== '—') && <IssueValues expected={expected} actual={actual} />}
          {!compact && issue.workerNote && <p><bdi>{issue.workerNote}</bdi></p>}
          {!compact && resolved && <p className={styles.muted}>
            <HistoryAuthor review={review} row={resolved} userId={userId} /> · {format.dateTime(resolved.createdAt)}
          </p>}
        </div>
        <div className={styles.issueActions}>
          {!compact && <ReviewIssueStatus issue={issue} />}
          <button className={compact ? styles.textAction : 'button'} type="button" onClick={() => open(issue.id)}>{t('reviewOpenIssue')}</button>
        </div>
      </li>;
    })}</ul>}
    {!compact && !issues.length && <RecordState state="empty" message={t('noFindings')} />}
    {onIssues && <button type="button" className={styles.textAction} onClick={onIssues}>{t('reviewSeeIssues')}
      <ArrowRight size={15} className="rtl-icon" aria-hidden="true" /></button>}
  </section>;
}

function IssueValues({ expected, actual }: { expected: string; actual: string }) {
  const { t } = useTranslation();
  return <div className={styles.issueValues}>
    <span><strong><bdi>{expected}</bdi></strong> <span className={styles.muted}>{t('expected')}</span></span>
    <ArrowRight size={14} className="rtl-icon" aria-hidden="true" />
    <span><strong><bdi>{actual}</bdi></strong> <span className={styles.muted}>{t('actual')}</span></span>
  </div>;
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
  const [includeViews, setIncludeViews] = useState(false);
  const latest = [...review.history].reverse();
  const activity = latest.filter(row => row.action !== 'viewed');
  const rows = compact ? activity.slice(0, 2) : includeViews ? latest : activity;
  return <section className={styles.panel + (compact ? ' ' + styles.summary : '')}>
    <div className={styles.panelHeading}><h2>{t(compact ? 'reviewRecentActivity' : 'reviewDetailHistory')}</h2>
      {!compact && latest.length !== activity.length && <label className={styles.viewToggle}>
        <input type="checkbox" checked={includeViews} onChange={event => setIncludeViews(event.currentTarget.checked)} />
        {t('reviewIncludeViews')}
      </label>}
    </div>
    {rows.length ? <ol className={compact ? styles.recent : styles.timeline}>{rows.map(row => {
      const Icon = row.action === 'approved' || row.action === 'resolved' ? Check : row.action === 'viewed' ? Eye :
        row.action === 'replied' ? MessageCircle : row.action === 'returned' ? CornerUpLeft : ClipboardList;
      return <li key={row.id}>
        {!compact && <span data-action={row.action} className={styles.itemIcon}><Icon size={15} aria-hidden="true" /></span>}
        <div className={styles.activityContent}>
          <h3>{t('reviewAction_' + row.action)}</h3>
          {row.issueId && <p className={styles.muted}>{t('reviewKind_' + (review.issues.find(issue => issue.id === row.issueId)?.kind ?? 'manual'))}</p>}
          {!compact && <p className={styles.muted}><HistoryAuthor review={review} row={row} userId={userId} /> · {t('reviewRevisionNumber', { revision: row.revision })}</p>}
          {!compact && row.note && <p className={styles.noteText}><bdi>{row.note}</bdi></p>}
        </div>
        <time className={styles.muted} dateTime={row.createdAt}>{format.dateTime(row.createdAt)}</time>
      </li>;
    })}</ol> : <RecordState state="empty" />}
    {onHistory && <button type="button" className={styles.textAction} onClick={onHistory}>{t('reviewViewHistory')}
      <ArrowRight size={15} className="rtl-icon" aria-hidden="true" /></button>}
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

  return <section className={styles.panel}>
    <div className={styles.panelHeading}>
      <div><button type="button" className="button" onClick={back}>{t('reviewAllIssues')}</button>
        <h2>{t('reviewKind_' + issue.kind)}</h2></div><ReviewIssueStatus issue={issue} />
    </div>
    {(expected !== '—' || actual !== '—' || issue.workerNote) && <div className={styles.issueSection}>
      {expected !== '—' || actual !== '—' ? <IssueValues expected={expected} actual={actual} /> : null}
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
