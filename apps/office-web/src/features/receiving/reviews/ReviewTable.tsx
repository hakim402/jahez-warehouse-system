import { ClipboardList, Eye, Package, UserRoundCog } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router';
import { ApiError } from '../../../api/client';
import { useSession } from '../../../app/session';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { RowMenu } from '../../../shared/ui/RowMenu';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import cardStyles from '../../../shared/ui/RecordCards.module.css';
import { ReviewReassignmentDialog } from './ReviewReassignmentDialog';
import { isDashboardReview, receiptReviewPath, useReviewRows, type DashboardReview, type ReviewRow, type WarehouseReview } from './review-api';
import styles from './Reviews.module.css';

const rowsPerPage = 8;
const actionId = (id: string) => 'review-actions-' + id;
export type ReviewTableMode = 'queue' | 'owner' | 'held';
type ReviewList<T> = {
  data: { pages: { reviews: T[] }[] } | undefined;
  isError: boolean; error: unknown; isFetching: boolean; refetch: () => Promise<unknown>;
  hasNextPage: boolean; isFetchingNextPage: boolean; fetchNextPage: () => Promise<unknown>;
};

export function ReviewTable<T extends WarehouseReview | DashboardReview>({ list, mode, include, onClear, warehouseName }: {
  list: ReviewList<T>; mode: ReviewTableMode; include?: (row: T) => boolean; onClear?: () => void; warehouseName?: string;
}) {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const { session } = useSession();
  const [page, setPage] = useState(0);
  const [reassign, setReassign] = useState<DashboardReview | null>(null);
  const records = Array.from(new Map(list.data?.pages.flatMap(item => item.reviews)
    .filter(item => !include || include(item)).map(item => [item.id, item])).values());
  const current = Math.min(page, Math.max(0, Math.ceil(records.length / rowsPerPage) - 1));
  const start = current * rowsPerPage;
  const visible = records.slice(start, start + rowsPerPage);
  const query = useReviewRows(visible, mode !== 'held');
  const dashboardRows = new Map<string, DashboardReview>();
  for (const row of visible) {
    if (isDashboardReview(row)) dashboardRows.set(row.id, row);
  }
  const tableRows = query.data?.map(row => ({ ...row, dashboard: dashboardRows.get(row.id) ?? null })) ?? [];
  const inaccessible = [list.error, query.error].some(error => error instanceof ApiError && [401, 403, 404].includes(error.status));
  const activeUserId = session?.user.id;
  const label = t(mode === 'held' ? 'reviewHeldReceipts' : 'reviewQueue');

  const isHeld = mode === 'held';
  const showWarehouse = mode === 'owner' || Boolean(warehouseName);
  const warehouseFor = ({ dashboard }: ReviewRow) => dashboard?.warehouseName ?? warehouseName;

  const renderReference = ({ detail, receiptNo, orderNo }: ReviewRow) => {
    const direct = detail.source === 'customer_delivery';
    const Icon = direct ? Package : ClipboardList;
    return <div className={styles.reference}>
      {!isHeld && <span className={styles.receiptIcon} data-direct={direct}><Icon size={16} aria-hidden="true" /></span>}
      <div><Link className="record-link" to={receiptReviewPath(detail.warehouseId, detail.id)}><bdi>{receiptNo}</bdi></Link>
        <bdi className="secondary-line">{direct ? t('directDelivery') : orderNo}</bdi></div>
    </div>;
  };
  const renderStatus = ({ detail, openIssues }: ReviewRow) => {
    const unexpected = detail.actualRevisions.at(-1)?.lines.filter(line => line.unexpectedKind) ?? [];
    return <><span className={styles.status} data-state={detail.status}>{t('reviewStatus_' + detail.status)}</span>
      <span className="secondary-line">
        {!detail.viewedAt && detail.status !== 'approved' && <><span className={styles.unread}>{t('reviewUnread')}</span> · </>}
        {openIssues ? t('reviewIssues', { count: openIssues }) : t('reviewNoIssues')}
        {unexpected.length > 0 && <span className="secondary-line">{t('unexpectedProducts')} · {format.quantity(unexpected.reduce((sum, line) => sum + (line.totalUnits ?? 0), 0))} {t('reviewTotalPieces')}</span>}
      </span></>;
  };

  const stock = (row: ReviewRow) => <dl className={styles.stock}>
    {(['held', 'released'] as const).map(state => <div key={state} data-stock={state} data-positive={Boolean(row[state])}>
      <dt>{t(state === 'held' ? 'reviewQueueHeld' : 'reviewQueueReleased')}</dt>
      <dd>{format.quantity(row[state])}</dd>
    </div>)}
  </dl>;
  const nextStep = ({ dashboard, detail }: ReviewRow) => {
    const assigned = dashboard?.assignee?.id === detail.assigneeId ? dashboard.assignee : null;
    const actor = dashboard?.revision === detail.revision ? dashboard.nextActor : undefined;
    const waitingForWorker = actor ? actor.kind === 'worker' : detail.status === 'returned' && Boolean(detail.workerId);
    const shouldAssign = mode === 'owner' && detail.status === 'new' && (!detail.assigneeId || assigned?.available === false);
    const pendingReply = detail.status === 'under_review' &&
      detail.issues.some(issue => issue.status === 'under_review' && detail.history.some(event => event.issueId === issue.id && event.action === 'replied'));
    const step = detail.status === 'approved' ? 'reviewQueueComplete' : waitingForWorker ? 'reviewQueueWorker' :
      shouldAssign ? 'reviewQueueAssign' : pendingReply ? 'reviewQueueReply' : 'reviewQueueContinue';
    const assignee = detail.assigneeId
      ? assigned?.name ?? t(detail.assigneeId === activeUserId ? 'reviewYou' : 'reviewReviewer')
      : t('reviewUnassigned');
    return <div className={styles.cellStack}>
      <strong>{t(step)}</strong>
      <span className="secondary-line">
        {waitingForWorker && actor?.name && <><bdi>{actor.name}</bdi> · </>}
        {detail.assigneeId ? <>{t('reviewAssignee')}: <bdi>{assignee}</bdi></> :
          <>{actor?.kind === 'owner' && <>{t('reviewActor_owner')} · </>}{assignee}</>}
      </span>
      {assigned?.available === false && <span data-assignee-unavailable className={'secondary-line ' + styles.alert}>{t('reviewUnavailable')}</span>}
    </div>;
  };
  const activity = ({ dashboard, detail }: ReviewRow) => {
    const latest = detail.history.at(-1);
    const timestamp = latest?.createdAt ?? detail.submittedAt;
    const minutes = Math.max(0, Math.floor((Date.now() - new Date(timestamp).getTime()) / 60_000));
    const age = minutes >= 1440 ? t('reviewDays', { value: format.quantity(Math.floor(minutes / 1440)) })
      : minutes >= 60 ? t('reviewHours', { value: format.quantity(Math.floor(minutes / 60)) })
      : t('reviewMinutes', { value: format.quantity(minutes) });
    return <div className={styles.cellStack}>
      <strong>{latest ? t('reviewAction_' + latest.action) : '—'}</strong>
      <span className="secondary-line">
        <time dateTime={timestamp} title={format.dateTime(timestamp)}>{t('reviewQueueAgo', { age })}</time>
        {dashboard?.revision === detail.revision && dashboard.overdue && <> · <strong className={styles.alert}>{t('reviewOverdue')}</strong></>}
      </span>
    </div>;
  };
  const actions = ({ dashboard, detail, receiptNo }: ReviewRow) => {
    if (mode !== 'owner' || !dashboard || detail.status === 'approved') return null;
    return <div className={styles.actions}>
      <RowMenu id={actionId(detail.id)} label={t('recordActions', { name: receiptNo })}>
        <DropdownMenu.Item asChild>
          <Link className="menu-item" to={receiptReviewPath(detail.warehouseId, detail.id)}>
            <Eye size={16} aria-hidden="true" />{t('viewReceipt')}
          </Link>
        </DropdownMenu.Item>
        <DropdownMenu.Item className="menu-item" onSelect={() => setReassign({ ...dashboard, revision: detail.revision })}>
          <UserRoundCog size={16} aria-hidden="true" />{t(detail.assigneeId ? 'reviewReassignAction' : 'reviewAssignAction')}
        </DropdownMenu.Item>
      </RowMenu>
    </div>;
  };
  const heldFields = [
    { key: 'reviewArrival', render: (row: ReviewRow) => <bdi>{format.dateTime(row.detail.arrivedAt)}</bdi> },
    { key: 'reviewStatus', render: renderStatus },
    { key: 'reviewHeldCartons', render: (row: ReviewRow) => <bdi className={styles.quantity} data-state="held">{format.quantity(row.held)}</bdi> },
  ];
  const queueFields = [
    ...(showWarehouse ? [{ key: 'reviewWarehouse', render: (row: ReviewRow) => <bdi className={styles.location}>{warehouseFor(row)}</bdi> }] : []),
    { key: 'reviewStatus', render: renderStatus },
    { key: 'reviewNextStep', render: nextStep },
    { key: 'reviewQueueCartons', render: stock },
    { key: 'reviewLastActivity', render: activity },
    ...(mode === 'owner' ? [{ key: 'actions', render: actions }] : []),
  ];
  const columns: RecordColumn<ReviewRow>[] = [
    { id: 'reference', header: t(isHeld ? 'reviewReferences' : 'receipt'), cell: ({ row }) => renderReference(row.original) },
    ...(isHeld ? heldFields : queueFields).map(({ key, render }): RecordColumn<ReviewRow> => ({
      id: key, header: key === 'actions' ? () => <span className="sr-only">{t(key)}</span> : t(key), cell: ({ row }) => render(row.original),
    })),
  ];

  const renderCards = (items: readonly ReviewRow[]) => <ul className={cardStyles.cards + (isHeld ? '' : ' ' + styles.queueCards)} aria-label={label}>
    {items.map(row => isHeld ? <li key={row.id}>
      {renderReference(row)}
      <dl className={cardStyles.metadata}>
        {heldFields.map(({ key, render }) => <div key={key}><dt>{t(key)}</dt><dd>{render(row)}</dd></div>)}
      </dl>
    </li> : <li key={row.id}>
      <div className={styles.cardHeader}>
        <div>{renderReference(row)}{showWarehouse && <bdi className={styles.cardWarehouse}>{warehouseFor(row)}</bdi>}</div>
        <div className={styles.cardStatus}>{renderStatus(row)}</div>
      </div>
      <div className={styles.cardStep}>
        <span className={styles.cardLabel}>{t('reviewNextStep')}</span>
        {nextStep(row)}
      </div>
      <div className={styles.cardFacts}>
        <div><span className={styles.cardLabel}>{t('reviewQueueCartons')}</span>{stock(row)}</div>
        <div><span className={styles.cardLabel}>{t('reviewLastActivity')}</span>{activity(row)}</div>
      </div>
      {actions(row)}
    </li>)}
  </ul>;

  const remaining = start + rowsPerPage < records.length;
  const pager = <div className="table-footer">
    <span aria-live="polite">{visible.length ? t('reviewShowing', {
      first: format.quantity(start + 1), last: format.quantity(start + visible.length),
    }) : null}</span>
    <div className={styles.footer}>
      {current > 0 && <button type="button" className="button" onClick={() => setPage(current - 1)}>{t('previousPage')}</button>}
      {remaining && <button type="button" className="button" onClick={() => setPage(current + 1)}>{t('nextPage')}</button>}
      {!remaining && list.hasNextPage && <button type="button" className="button" disabled={list.isFetching}
        onClick={() => { void list.fetchNextPage(); }}>{list.isFetchingNextPage ? t('loadingRecords') : t('reviewLoadMore')}</button>}
    </div>
  </div>;

  if (inaccessible) return <RecordState state="error" message={t('receiptUnavailable')} />;

  return <QueryState query={list}>
    {visible.length ? <QueryState query={query}><div className={styles.table} data-mode={mode}><DataTable records={tableRows}
      columns={columns} label={label} footer={pager} renderCards={renderCards} paginate={false} /></div></QueryState>
      : <><RecordState state={onClear || list.hasNextPage ? 'noResults' : 'empty'}
        message={list.hasNextPage ? t('reviewNoPageMatches') : undefined} action={onClear} />{list.hasNextPage && pager}</>}
    {reassign && <ReviewReassignmentDialog key={reassign.id} review={reassign} returnFocus={() => document.getElementById(actionId(reassign.id))} onClose={() => setReassign(null)} />}
  </QueryState>;
}
