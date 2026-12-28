import { ArrowLeft, ArrowRight, Boxes, Check, ClipboardList, CornerUpLeft, Eye, FileText, Image, MessageCircle } from 'lucide-react';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import type { WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { RecordState } from '../../../shared/ui/RecordState';
import { PrivateFileDialog } from '../../files/components/PrivateFileDialog';
import type { OfficeFile } from '../../files/files-api';
import type { ReceiptReview, ReviewHistory, ReviewIssue } from './review-api';
import { canChangeIssue } from './ReviewIssueDialog';
import { matchesIssueEvidence } from './ApprovalChecks';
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

export function ReviewIssues({ review, userId, open, compact = false, onIssues, rowLabels }: {
  review: ReceiptReview; userId: string; open: (id: string) => void; compact?: boolean; onIssues?: () => void; rowLabels?: ReadonlyMap<string, string>;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const openIssues = review.issues.filter(issue => issue.status !== 'resolved');
  const issues = compact ? openIssues.slice(0, 3) :
    rowLabels ? [...openIssues, ...review.issues.filter(issue => issue.status === 'resolved')] : review.issues;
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
          {!compact && rowLabels && <p className={styles.muted}><bdi>{issue.receiptLineId
            ? rowLabels.get(issue.receiptLineId) || t('directEvidenceUnidentifiedRow') : t('directWholeDelivery')}</bdi></p>}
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

function historyIcon(action: ReviewHistory['action']) {
  return action === 'approved' || action === 'resolved' ? Check : action === 'viewed' ? Eye :
    action === 'replied' ? MessageCircle : action === 'returned' ? CornerUpLeft : ClipboardList;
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
      const Icon = historyIcon(row.action);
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

export function OpenReviewIssue({ review, scope, issue, userId, canEdit, evidence, evidenceLoading, act, back }: {
  review: ReceiptReview; scope: WarehouseScope; issue: ReviewIssue; userId: string; canEdit: boolean;
  evidence?: OfficeFile[]; evidenceLoading: boolean;
  act: (action: 'return' | 'resolve') => void; back: () => void;
}) {
  const { t } = useTranslation();
  useReviewView(review, issue);
  const canReturn = canEdit && canChangeIssue(review, issue, 'return');
  const canResolve = canEdit && canChangeIssue(review, issue, 'resolve');

  return <div className={styles.issueWorkspace}>
    <div className={styles.panel + ' ' + styles.openIssueSummary}>
      <div className={styles.openIssueIdentity}>
        <button type="button" className={styles.textAction} onClick={back}>
          <ArrowLeft size={15} className="rtl-icon" aria-hidden="true" />{t('reviewAllIssues')}
        </button>
        <h2>{t('reviewKind_' + issue.kind)}</h2>
        <div className={styles.issueContext}>
          {issue.kind === 'packing' && <span className={styles.muted}>{t('unitsPerCarton')}</span>}
          {issue.kind === 'units' && <span className={styles.muted}>{t('reviewTotalPieces')}</span>}
          <ReviewIssueStatus issue={issue} />
        </div>
        {issue.workerNote && <p className={styles.issueNote}><bdi>{issue.workerNote}</bdi></p>}
      </div>
      <IssueComparison issue={issue} />
    </div>
    <div className={styles.openIssueColumns}>
      <section className={styles.panel + ' ' + styles.openIssuePanel}>
        <h3>{t('reviewIssueActivity')}</h3>
        <IssueThread review={review} issue={issue} userId={userId} />
        {issue.status === 'returned' && <p className={styles.notice + ' ' + styles.issueNote}>{t('reviewAwaitReply')}</p>}
        {(canReturn || canResolve) && <div className={styles.issueSection + ' workspace-actions'}>
          {canReturn && <button type="button" className="button" onClick={() => act('return')}>
            <CornerUpLeft size={16} className="rtl-icon" aria-hidden="true" />{t('reviewReturnIssue')}
          </button>}
          {canResolve && <button type="button" className="button button-primary" onClick={() => act('resolve')}>
            <Check size={16} aria-hidden="true" />{t('reviewResolveIssue')}
          </button>}
        </div>}
      </section>
      <IssueEvidence direct={review.source === 'customer_delivery'} scope={scope} issue={issue} files={evidence} loading={evidenceLoading} />
    </div>
  </div>;
}

function IssueComparison({ issue }: { issue: ReviewIssue }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const [expected, actual] = issueNumbers(issue, format);
  const difference = issue.expected === null || issue.actual === null ? 0 : issue.actual - issue.expected;
  const deltaKey = issue.kind === 'packing' ? (difference < 0 ? 'reviewIssueFewerPerCarton' : 'reviewIssueMorePerCarton') :
    issue.kind === 'units' ? (difference < 0 ? 'reviewIssueFewerPieces' : 'reviewIssueMorePieces') : undefined;
  if (expected === '—' && actual === '—') return null;
  return <div className={styles.issueComparison}>
    <dl aria-label={t('reviewComparison')}>
      <div><dt>{t(issue.kind === 'packing' ? 'ordered' : 'expected')}</dt><dd><bdi>{expected}</bdi></dd></div>
      <div><dt>{t(issue.kind === 'packing' || issue.kind === 'units' ? 'received' : 'actual')}</dt><dd><bdi>{actual}</bdi></dd></div>
    </dl>
    <ArrowRight size={16} className={styles.issueComparisonArrow + ' rtl-icon'} aria-hidden="true" />
    {Boolean(difference) && deltaKey && <p className={styles.difference}>{t(deltaKey, { value: format.quantity(Math.abs(difference)) })}</p>}
  </div>;
}

function IssueThread({ review, issue, userId }: { review: ReceiptReview; issue: ReviewIssue; userId: string }) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const thread = review.history.filter(row => row.issueId === issue.id && ['returned', 'replied', 'resolved'].includes(row.action));
  if (!thread.length) return <p className={styles.muted + ' ' + styles.issueNote}>{t('reviewIssueNoActivity')}</p>;
  return <ol className={styles.timeline + ' ' + styles.issueTimeline}>{thread.map(row => {
    const Icon = historyIcon(row.action);
    return <li key={row.id}>
      <span data-action={row.action} className={styles.itemIcon}><Icon size={15} aria-hidden="true" /></span>
      <div className={styles.activityContent}>
        <div className={styles.issueContext}>
          <h4>{t('reviewAction_' + row.action)}</h4>
          <span className={styles.issueRevision}>{t('reviewRevisionNumber', { revision: row.revision })}</span>
        </div>
        <p className={styles.muted}><HistoryAuthor review={review} row={row} userId={userId} /> · <time dateTime={row.createdAt}>{format.dateTime(row.createdAt)}</time></p>
        {row.note && <p className={styles.noteText}><bdi>{row.note}</bdi></p>}
      </div>
    </li>;
  })}</ol>;
}

function IssueEvidence({ scope, issue, files, loading, direct }: {
  scope: WarehouseScope; issue: ReviewIssue; files: OfficeFile[] | undefined; loading: boolean; direct: boolean;
}) {
  const { t } = useTranslation();
  const [selected, setSelected] = useState<OfficeFile>();
  return <section className={styles.panel + ' ' + styles.openIssuePanel}>
    <h3>{t('reviewRequestedEvidence')}</h3>
    {issue.requiredEvidence.length ? <ul className={styles.issueEvidenceList}>{issue.requiredEvidence.map(purpose => {
      const matches = files?.filter(file => matchesIssueEvidence(file, issue, purpose, direct));
      const uploaded = Boolean(matches?.length);
      const label = t('reviewEvidence_' + purpose);
      return <li key={purpose}>
        <div className={styles.issueEvidenceHeading}>
          <strong>{label}</strong>
          <span className={styles.issueStatus} data-status={uploaded ? 'resolved' : matches ? 'returned' : undefined}>
            {t(uploaded ? 'reviewEvidenceReceived' : matches ? 'reviewEvidencePending' : loading ? 'loadingRecords' : 'reviewEvidenceUnknown')}
          </span>
        </div>
        {matches?.map(file => {
          const image = file.contentType.startsWith('image/');
          const Icon = image ? Image : FileText;
          const name = file.originalName || label;
          return <div key={file.id} className={styles.issueEvidenceFile}>
            <div className={styles.issueContext}>
              <span className={styles.itemIcon}><Icon size={15} aria-hidden="true" /></span>
              <bdi className={styles.muted}>{name}</bdi>
            </div>
            <button type="button" className="button" aria-label={t('reviewPreview') + ' ' + name} onClick={() => setSelected(file)}>
              <Eye size={15} aria-hidden="true" />{t(image ? 'reviewPreviewPhoto' : 'reviewPreview')}
            </button>
          </div>;
        })}
      </li>;
    })}</ul> : <p className={styles.muted + ' ' + styles.issueNote}>{t('reviewNoEvidenceRequested')}</p>}
    {selected && <PrivateFileDialog scope={scope} fileId={selected.id}
      name={selected.originalName || t('reviewEvidence_' + selected.purpose)} onClose={() => setSelected(undefined)} />}
  </section>;
}
