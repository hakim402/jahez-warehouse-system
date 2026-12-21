import { reviewQueuePath } from './review-paths';
import { useEffect, useRef, useState } from 'react';
import { ArrowLeft, ClipboardList } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link, Navigate, useLocation, useParams, useSearchParams } from 'react-router';
import { ApiError } from '../../../api/client';
import { useSession } from '../../../app/session';
import { useOfficeRecordWarehouseScope, type WarehouseScope } from '../../../app/use-warehouse-scope';
import { useRecordFormat } from '../../../shared/format-record';
import { RecordState } from '../../../shared/ui/RecordState';
import { StatusBadge } from '../../../shared/ui/StatusBadge';
import { WarehouseState } from '../../../shared/ui/WarehouseState';
import { SupplierPaperwork, isSupplierPaperwork } from '../../files/components/SupplierPaperwork';
import { useOrder } from '../../orders/order-api';
import { ReceiptEvidence } from '../components/ReceiptEvidence';
import { useReceipt, useReceiptEvidence } from '../receiving-api';
import { ApprovalChecks, approvalChecks } from './ApprovalChecks';
import { ReceiptApproval } from './ReceiptApproval';
import { ReviewComparison } from './ReviewComparison';
import { ReviewIssueDialog } from './ReviewIssueDialog';
import { OpenReviewIssue, ReviewHistoryPanel, ReviewIssues } from './ReviewIssues';
import { useReceiptReview, useRefreshReviews, type ReceiptReview, type ReviewIssue } from './review-api';
import { useReviewView } from './use-review-view';
import styles from './ReviewDetail.module.css';

const sections = [
  { id: 'comparison', label: 'reviewComparison' },
  { id: 'issues', label: 'reviewDetailIssues' },
  { id: 'history', label: 'reviewDetailHistory' },
  { id: 'evidence', label: 'reviewDetailEvidence' },
  { id: 'approval', label: 'approvalTab' },
] as const;
type Section = typeof sections[number]['id'];

function BackLink() {
  const { t } = useTranslation();
  return <Link className="back-link" to={reviewQueuePath}>
    <ArrowLeft className="rtl-icon" size={15} aria-hidden="true" />{t('reviewQueue')}
  </Link>;
}

export default function ReviewDetailPage() {
  const { t } = useTranslation();
  const { state } = useLocation();
  const fromInbox = state?.openedFromInbox === true;
  const scope = useOfficeRecordWarehouseScope(fromInbox);
  const { reviewId = '' } = useParams();
  const [params] = useSearchParams();
  const requested = params.get('warehouseId');
  const query = useReceiptReview(!requested || requested === scope.warehouseId ? scope.warehouseId : undefined, reviewId);

  if (fromInbox && (scope.active.message === 'warehouseDenied' || query.error instanceof ApiError && [401, 403, 404].includes(query.error.status))) {
    return <Navigate to="/inbox?unavailable=1" replace />;
  }
  if (!scope.canRead || !scope.warehouseId) return <><BackLink /><WarehouseState active={scope.active} /></>;
  const wrongWarehouse = requested && requested !== scope.warehouseId;
  const denied = query.error instanceof ApiError && [401, 403, 404].includes(query.error.status);
  if (wrongWarehouse || denied || query.isError && !query.data) return <><BackLink />
    <RecordState state="error" message={wrongWarehouse || denied ? t('receiptUnavailable') : undefined}
      action={wrongWarehouse || denied ? undefined : () => { void query.refetch(); }} />
  </>;
  const review = query.data;
  if (!review) return <><BackLink /><RecordState state="loading" /></>;
  return <ReviewWorkspace key={review.warehouseId + '/' + review.id} review={review} scope={scope}
    reload={async () => {
      const result = await query.refetch({ throwOnError: true });
      if (!result.data) throw new Error('Review response missing');
      return result.data;
    }} />;
}

function ReviewWorkspace({ review, scope, reload }: {
  review: ReceiptReview; scope: WarehouseScope; reload: () => Promise<ReceiptReview>;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const { session } = useSession();
  const [params, setParams] = useSearchParams();
  const receipt = useReceipt(scope, review.receiptId);
  const order = useOrder(scope, review.orderId);
  const evidence = useReceiptEvidence(scope, receipt.isError ? undefined : receipt.data);
  const refresh = useRefreshReviews();
  const [draft, setDraft] = useState<{ issue: ReviewIssue; action: 'return' | 'resolve' }>();
  const [approvalVisited, setApprovalVisited] = useState(false);
  const body = useRef<HTMLDivElement>(null);
  const focusBody = useRef(false);
  const userId = session?.user.id ?? '';
  const canEdit = session?.user.role === 'owner' || session?.user.role === 'trader' && review.assigneeId === userId;
  const section = sections.find(item => item.id === params.get('tab'))?.id ?? (params.has('issue') ? 'issues' : 'comparison');
  const issueId = section === 'issues' ? params.get('issue') : null;
  const issue = review.issues.find(item => item.id === issueId);
  const ready = Boolean(receipt.data && order.data && !receipt.isError && !order.isError);
  useReviewView(review, undefined, ready);

  useEffect(() => {
    if (ready && focusBody.current) {
      body.current?.focus();
      focusBody.current = false;
    }
  }, [ready, section, issueId]);

  useEffect(() => { if (section === 'approval') setApprovalVisited(true); }, [section]);

  function open(section: Section, issueId?: string) {
    focusBody.current = true;
    setParams(previous => {
      const next = new URLSearchParams(previous);
      next.set('tab', section);
      if (issueId) next.set('issue', issueId);
      else next.delete('issue');
      return next;
    });
  }

  const denied = [receipt.error, order.error].some(error => error instanceof ApiError && [401, 403, 404].includes(error.status));
  if (denied || receipt.isError && !receipt.data || order.isError && !order.data) {
    return <><BackLink /><RecordState state="error" message={denied ? t('receiptUnavailable') : undefined}
      action={denied ? undefined : () => { void receipt.refetch(); void order.refetch(); }} /></>;
  }
  if (!receipt.data || !order.data) return <><BackLink /><RecordState state="loading" /></>;

  const files = evidence.isError ? undefined : evidence.data;
  const checks = approvalChecks(review, files);
  const openIssue = (id: string) => open('issues', id);
  const openEvidence = () => open('evidence');

  return <div className={styles.workspace}>
    <BackLink />
    <header className="workspace-heading">
      <div className="workspace-actions">
        <h1><bdi>{receipt.data.receiptNo}</bdi></h1>
        {review.stockState !== 'posted' && <StatusBadge status={review.stockState === 'held' ? 'reviewHeldStock' : 'reviewStockReleased'} />}
        <StatusBadge status={'reviewStatus_' + review.status} />
      </div>
      <Link className="button" to={'/orders/' + order.data.id + '?' + new URLSearchParams({ warehouseId: review.warehouseId })} state={{ openedFromInbox: true }}>
        <ClipboardList size={17} aria-hidden="true" />{t('reviewViewOrder')}
      </Link>
    </header>
    <dl className={'surface record-details ' + styles.receiptContext}>
      <div><dt>{t('orderNo')}</dt><dd><bdi>{order.data.orderNo}</bdi></dd></div>
      <div><dt>{t('reviewWarehouse')}</dt><dd><bdi>{scope.active.warehouse?.name}</bdi></dd></div>
      <div><dt>{t('reviewArrival')}</dt><dd>{format.dateTime(review.arrivedAt)}</dd></div>
    </dl>
    <nav className={'surface ' + styles.sections} aria-label={t('reviewDetailNavigation')}>
      {sections.map(item => <button key={item.id} type="button" className="button" aria-current={section === item.id ? 'page' : undefined}
        onClick={() => { if (section !== item.id || issueId) open(item.id); }}>{t(item.label)}</button>)}
    </nav>
    <div ref={body} tabIndex={-1} className={styles.body}>
      {section === 'comparison' && <div className={styles.layout}>
        <ReviewComparison review={review} note={receipt.data.workerNote ?? undefined} />
        <aside className={styles.side}>
          {review.stockState === 'held' && canEdit && <ApprovalChecks checks={checks} revision={review.revision} openIssue={openIssue} openEvidence={openEvidence}>
            <button type="button" className="button" disabled={!checks.evidenceReady || Boolean(checks.issues.length || checks.missing.length)}
              onClick={() => open('approval')}>{t('approvalReview')}</button>
          </ApprovalChecks>}
          <ReviewIssues review={review} compact open={id => open('issues', id)} />
          <SupplierPaperwork scope={scope} query={evidence} />
          <ReviewHistoryPanel review={review} userId={userId} compact onHistory={() => open('history')} />
        </aside>
      </div>}
      {section === 'issues' && (issue
        ? <OpenReviewIssue key={issue.id} review={review} issue={issue} userId={userId} canEdit={canEdit}
            evidence={evidence.isError ? undefined : evidence.data} act={action => setDraft({ issue, action })} back={() => open('issues')} />
        : <ReviewIssues review={review} open={id => open('issues', id)} />)}
      {section === 'history' && <ReviewHistoryPanel review={review} userId={userId} />}
      {(section === 'approval' || approvalVisited) && <div hidden={section !== 'approval'}>
        <ReceiptApproval review={review} scope={scope} receipt={receipt.data} order={order.data} files={files}
          canEdit={canEdit} active={section === 'approval'} openIssue={openIssue} openEvidence={openEvidence}
          reload={reload} refreshEvidence={() => { void evidence.refetch(); }} />
      </div>}
      {section === 'evidence' && <div className={styles.evidence}>
        <SupplierPaperwork scope={scope} query={evidence} />
        <section className={'surface workspace-panel ' + styles.panel}>
          <h2>{t('photoEvidence')}</h2>
          <ReceiptEvidence scope={scope} files={evidence.data?.filter(file => !isSupplierPaperwork(file))}
            loading={evidence.isLoading} error={evidence.isError} retry={() => { void evidence.refetch(); }} />
        </section>
      </div>}
    </div>
    {draft && <ReviewIssueDialog review={review} issue={draft.issue} action={draft.action} reload={reload}
      onClose={() => setDraft(undefined)} onSaved={() => { setDraft(undefined); void refresh(); }} />}
  </div>;
}
