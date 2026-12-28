import { reviewQueuePath } from './review-paths';
import { useEffect, useId, useRef, useState } from 'react';
import { ArrowLeft, ArrowRight, CircleAlert, ClipboardList, Columns3, History, LockKeyhole, Paperclip, ShieldCheck } from 'lucide-react';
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
import { UnexpectedProducts } from './UnexpectedProducts';
import { ReviewIssueDialog } from './ReviewIssueDialog';
import { OpenReviewIssue, ReviewHistoryPanel, ReviewIssues } from './ReviewIssues';
import { useReceiptReview, useRefreshReviews, type ReceiptReview, type ReviewIssue } from './review-api';
import { DeliveryCustomer } from './DeliveryCustomer';
import { useReviewView } from './use-review-view';
import styles from './ReviewDetail.module.css';

const sections = [
  { id: 'comparison', label: 'reviewComparison', icon: Columns3 },
  { id: 'issues', label: 'reviewDetailIssues', icon: CircleAlert },
  { id: 'evidence', label: 'reviewDetailEvidence', icon: Paperclip },
  { id: 'approval', label: 'approvalTab', icon: ShieldCheck },
  { id: 'history', label: 'reviewDetailHistory', icon: History },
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
  const { t, i18n } = useTranslation();
  const tabId = useId();
  const format = useRecordFormat();
  const { session } = useSession();
  const [params, setParams] = useSearchParams();
  const receipt = useReceipt(scope, review.receiptId);
  const direct = review.source === 'customer_delivery';
  const order = useOrder(scope, direct ? '' : review.orderId ?? '');
  const evidence = useReceiptEvidence(scope, receipt.isError ? undefined : receipt.data);
  const refresh = useRefreshReviews();
  const [draft, setDraft] = useState<{ issue?: ReviewIssue; receiptLineId?: string; action: 'return' | 'resolve' }>();
  const [approvalVisited, setApprovalVisited] = useState(false);
  const body = useRef<HTMLDivElement>(null);
  const focusBody = useRef(false);
  const userId = session?.user.id ?? '';
  const canEdit = session?.user.role === 'owner' || session?.user.role === 'trader' && review.assigneeId === userId;
  const section = sections.find(item => item.id === params.get('tab'))?.id ?? (params.has('issue') ? 'issues' : 'comparison');
  const issueId = section === 'issues' ? params.get('issue') : null;
  const issue = review.issues.find(item => item.id === issueId);
  const reviewLines = review.actualRevisions.at(-1)?.lines ?? [];
  const evidenceRow = direct && section === 'evidence'
    ? reviewLines.find(line => line.receiptLineId === params.get('row')) : undefined;
  const ready = Boolean(receipt.data && (direct || order.data) && !receipt.isError && !order.isError);
  useReviewView(review, undefined, ready);

  useEffect(() => {
    if (ready && focusBody.current) {
      body.current?.focus();
      focusBody.current = false;
    }
  }, [ready, section, issueId, evidenceRow?.receiptLineId]);

  useEffect(() => { if (section === 'approval') setApprovalVisited(true); }, [section]);

  function open(section: Section, issueId?: string, focus = true, rowId?: string) {
    focusBody.current = focus;
    setParams(previous => {
      const next = new URLSearchParams(previous);
      next.set('tab', section);
      if (issueId) next.set('issue', issueId);
      else next.delete('issue');
      if (rowId) next.set('row', rowId);
      else next.delete('row');
      return next;
    });
  }

  const denied = [receipt.error, order.error].some(error => error instanceof ApiError && [401, 403, 404].includes(error.status));
  if (denied || receipt.isError && !receipt.data || order.isError && !order.data) {
    return <><BackLink /><RecordState state="error" message={denied ? t('receiptUnavailable') : undefined}
      action={denied ? undefined : () => { void receipt.refetch(); void order.refetch(); }} /></>;
  }
  if (!receipt.data || (!direct && !order.data)) return <><BackLink /><RecordState state="loading" /></>;

  const files = evidence.isError ? undefined : evidence.data;
  const photos = files?.filter(file => !isSupplierPaperwork(file) &&
    (!evidenceRow || file.entityType === 'receipt_line' && file.entityId === evidenceRow.receiptLineId));
  const rowLabels = direct ? new Map(reviewLines.map((line, index) => {
    const row = t('directRowNumber', { number: format.quantity(index + 1) });
    return [line.receiptLineId, line.observedName ? row + ' · ' + line.observedName : row];
  })) : undefined;
  const showPaperwork = !evidenceRow && (!direct || files?.some(isSupplierPaperwork));
  const checks = approvalChecks(review, files);
  const openIssue = (id: string) => open('issues', id);
  const openEvidence = () => open('evidence');
  const openRowEvidence = (rowId?: string) => open('evidence', undefined, true, rowId);
  const delivery = receipt.data.delivery;
  const issueCount = checks.issues.length;
  const approvalBlocked = !checks.evidenceReady || checks.customerMissing || issueCount > 0 ||
    checks.missing.length > 0 || checks.unexpected.length > 0;

  return <div className={styles.workspace}>
    <BackLink />
    <header className={'workspace-heading ' + styles.titleBar + (direct ? ' ' + styles.deliveryTitle : '')}>
      {direct && <span className={styles.deliveryType}>{t('directDelivery')}</span>}
      <div className={styles.identity}>
        <h1><bdi>{receipt.data.receiptNo}</bdi></h1>
        <div className={styles.statuses}>
          {(direct || review.stockState !== 'posted') && <StatusBadge status={review.stockState === 'held' ? 'reviewHeldStock' : 'reviewStockReleased'} />}
          <StatusBadge status={'reviewStatus_' + review.status} />
        </div>
      </div>
      {order.data && !direct && <Link className="button" to={'/orders/' + order.data.id + '?' + new URLSearchParams({ warehouseId: review.warehouseId })} state={{ openedFromInbox: true }}>
        <ClipboardList size={17} aria-hidden="true" />{t('reviewViewOrder')}
      </Link>}
    </header>
    {direct ? <dl className={styles.deliveryContext}>
      <div><dt>{t('reviewArrival')}</dt><dd>{format.dateTime(review.arrivedAt)}</dd></div>
      {delivery?.shippingMark && <div><dt>{t('shippingMark')}</dt><dd><bdi>{delivery.shippingMark}</bdi></dd></div>}
      {delivery?.receivingArea && <div><dt>{t('approvalArea')}</dt><dd><bdi>{delivery.receivingArea}</bdi></dd></div>}
    </dl> : <dl className={'record-details ' + styles.receiptContext}>
      <div><dt>{t('orderNo')}</dt><dd><bdi>{order.data?.orderNo}</bdi></dd></div>
      <div><dt>{t('reviewWarehouse')}</dt><dd><bdi>{scope.active.warehouse?.name}</bdi></dd></div>
      <div><dt>{t('reviewArrival')}</dt><dd>{format.dateTime(review.arrivedAt)}</dd></div>
    </dl>}
    <nav className={styles.sections} role="tablist" aria-label={t('reviewDetailNavigation')}>
      {sections.map(({ id, label, icon: Icon }, index) => <button key={id} type="button" role="tab" id={tabId + id}
        aria-controls={tabId + 'panel'} aria-selected={section === id} tabIndex={section === id ? 0 : -1}
        onClick={() => { if (section !== id || issueId || evidenceRow) open(id, undefined, false); }}
        onKeyDown={event => {
          const forward = i18n.dir() === 'rtl' ? 'ArrowLeft' : 'ArrowRight';
          const backward = forward === 'ArrowRight' ? 'ArrowLeft' : 'ArrowRight';
          const next = event.key === 'Home' ? 0 : event.key === 'End' ? sections.length - 1 :
            event.key === forward ? (index + 1) % sections.length :
            event.key === backward ? (index + sections.length - 1) % sections.length : undefined;
          if (next === undefined) return;
          event.preventDefault();
          const target = sections[next].id;
          open(target, undefined, false);
          document.getElementById(tabId + target)?.focus();
        }}><Icon size={16} aria-hidden="true" />{t(label)}
        {direct && id === 'issues' && issueCount > 0 && <span className={styles.count} aria-hidden="true">{format.quantity(issueCount)}</span>}
        {direct && id === 'evidence' && Boolean(files?.length) && <span className={styles.count} aria-hidden="true">{format.quantity(files?.length ?? 0)}</span>}
      </button>)}
    </nav>
    <div ref={body} tabIndex={0} role="tabpanel" id={tabId + 'panel'} aria-labelledby={tabId + section} className={styles.body}>
      {section === 'comparison' && <div className={styles.layout}>
        <div className={styles.side}>
          {direct && <DeliveryCustomer review={review} delivery={receipt.data.delivery} canEdit={canEdit} reload={reload} />}
          <UnexpectedProducts review={review} canEdit={canEdit} reload={reload} openIssue={openIssue} openEvidence={openRowEvidence}
            returnLine={lineId => setDraft({ receiptLineId: lineId, action: 'return' })}
            submission={direct ? <ReviewComparison review={review} note={receipt.data.workerNote ?? undefined} embedded /> : undefined} />
          {!direct && <ReviewComparison review={review} note={receipt.data.workerNote ?? undefined} />}
        </div>
        <aside className={styles.side}>
          {review.stockState === 'held' && (canEdit || direct) &&
            <ApprovalChecks checks={checks} revision={review.revision} openIssue={openIssue} openEvidence={openEvidence} deliverySummary={direct}>
              {canEdit && <button type="button" className="button" disabled={approvalBlocked}
                onClick={() => open('approval')}>{direct && approvalBlocked && <LockKeyhole size={15} aria-hidden="true" />}{t('approvalReview')}</button>}
            </ApprovalChecks>}
          {!direct && <>
            <ReviewIssues review={review} compact userId={userId} open={openIssue} onIssues={() => open('issues')} />
            <section className={styles.panel + ' ' + styles.summary} aria-label={t('reviewDetailEvidence')}>
              <div className={styles.panelHeading}><h2>{t('reviewDetailEvidence')}</h2>
                {files && <span className={styles.count}>{t('reviewFileCount', { count: files.length })}</span>}</div>
              <button type="button" className={styles.textAction} onClick={openEvidence}>{t('reviewViewEvidence')}
                <ArrowRight size={15} className="rtl-icon" aria-hidden="true" /></button>
            </section>
          </>}
          <ReviewHistoryPanel review={review} userId={userId} compact onHistory={() => open('history')} />
        </aside>
      </div>}
      {section === 'issues' && <div className={styles.side}>
        {!direct && <UnexpectedProducts review={review} canEdit={canEdit} reload={reload} openIssue={openIssue} openEvidence={openRowEvidence} />}
        {issue ? <OpenReviewIssue key={issue.id} review={review} scope={scope} issue={issue} userId={userId} canEdit={canEdit}
            evidence={files} evidenceLoading={evidence.isLoading} act={action => setDraft({ issue, action })} back={() => open('issues')} />
          : <ReviewIssues review={review} userId={userId} open={openIssue} rowLabels={rowLabels} />}
        {direct && !issue && <UnexpectedProducts review={review} canEdit={canEdit} reload={reload} openIssue={openIssue} openEvidence={openRowEvidence} />}
      </div>}
      {section === 'history' && <ReviewHistoryPanel review={review} userId={userId} />}
      {(section === 'approval' || approvalVisited) && <div hidden={section !== 'approval'}>
        <ReceiptApproval review={review} scope={scope} receipt={receipt.data} order={order.data} files={files}
          canEdit={canEdit} active={section === 'approval'} openIssue={openIssue} openEvidence={openEvidence}
          reload={reload} refreshEvidence={() => { void evidence.refetch(); }} />
      </div>}
      {section === 'evidence' && <div className={showPaperwork ? styles.evidence : undefined}>
        {showPaperwork && <SupplierPaperwork scope={scope} query={evidence} reviewLayout />}
        <section className={styles.panel}>
          <div className={styles.panelHeading}><div><h2>{t(evidenceRow ? 'directRowEvidence' : 'photoEvidence')}</h2>
            {evidenceRow && <p className={styles.muted}><bdi>{evidenceRow.observedName}</bdi></p>}</div>
            {photos && <span className={styles.count}>{t('reviewFileCount', { count: photos.length })}</span>}</div>
          {evidenceRow && <button className={styles.textAction} type="button" onClick={openEvidence}>{t('directAllEvidence')}</button>}
          <ReceiptEvidence scope={scope} files={photos} rowLabels={rowLabels}
            loading={evidence.isLoading} error={evidence.isError} retry={() => { void evidence.refetch(); }} />
        </section>
      </div>}
    </div>
    {draft && <ReviewIssueDialog review={review} issue={draft.issue} receiptLineId={draft.receiptLineId} action={draft.action} reload={reload}
      onClose={() => setDraft(undefined)} onSaved={() => { setDraft(undefined); void refresh(); }} />}
  </div>;
}
