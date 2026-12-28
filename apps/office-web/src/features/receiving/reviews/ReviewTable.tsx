import { Eye, UserRoundCog } from 'lucide-react';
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

export function ReviewTable<T extends WarehouseReview | DashboardReview>({ list, mode, include, onClear }: {
  list: ReviewList<T>; mode: ReviewTableMode; include?: (row: T) => boolean; onClear?: () => void;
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

  const renderReference = ({ detail, receiptNo, orderNo }: ReviewRow) => {
    const receiptPath = receiptReviewPath(detail.warehouseId, detail.id);
    return <><Link className="record-link" to={receiptPath}><bdi>{receiptNo}</bdi></Link>
      <bdi className="secondary-line">{detail.source === 'customer_delivery' ? t('directDelivery') : orderNo}</bdi></>;
  };
  const renderStatus = ({ detail, openIssues }: ReviewRow) => {
    return <><span className={styles.status} data-state={detail.status}>{t('reviewStatus_' + detail.status)}</span>
      <span className="secondary-line">
        {!detail.viewedAt && detail.status !== 'approved' && <><span className={styles.unread}>{t('reviewUnread')}</span> · </>}
        {openIssues ? t('reviewIssues', { count: openIssues }) : t('reviewNoIssues')}
        {detail.actualRevisions.at(-1)?.lines.some(line => line.unexpectedKind) && <span className="secondary-line">{t('unexpectedProducts')} · {format.quantity(detail.actualRevisions.at(-1)?.lines.filter(line => line.unexpectedKind).reduce((sum, line) => sum + (line.totalUnits ?? 0), 0) ?? null)} {t('reviewTotalPieces')}</span>}
      </span></>;
  };
  const arrival = (row: ReviewRow) => <bdi>{format.dateTime(row.detail.arrivedAt)}</bdi>;
  const renderQuantity = (state: 'held' | 'released', row: ReviewRow) => {
    const count = row[state];
    return count ? <bdi className={styles.quantity} data-state={state}>{format.quantity(count)}</bdi> : format.quantity(count);
  };
  const assignee = ({ dashboard, detail }: ReviewRow) => {
    if (!detail.assigneeId) return <span className="muted-text">{t('reviewUnassigned')}</span>;
    const assigned = dashboard?.assignee?.id === detail.assigneeId ? dashboard.assignee : null;
    return <><bdi>{assigned?.name ?? t(detail.assigneeId === activeUserId ? 'reviewYou' : 'reviewReviewer')}</bdi>
      {assigned?.available === false && <span data-assignee-unavailable className={'secondary-line ' + styles.alert}>{t('reviewUnavailable')}</span>}</>;
  };
  const nextActor = ({ dashboard, detail }: ReviewRow) => {
    if (detail.status === 'approved') return '—';
    const actor = dashboard?.revision === detail.revision ? dashboard.nextActor : null;
    const actorKind = actor?.kind ?? (detail.status === 'returned' ? 'worker' : detail.assigneeId ? 'reviewer' : 'owner');
    return <><span>{t('reviewActor_' + actorKind)}</span>
      {actor?.name && <bdi className="secondary-line">{actor.name}</bdi>}</>;
  };
  const activity = ({ dashboard, detail }: ReviewRow) => {
    const latest = detail.history.at(-1);
    const seconds = dashboard?.ageSeconds ?? Math.max(0, Math.floor((Date.now() - new Date(detail.submittedAt).getTime()) / 1000));
    const minutes = Math.floor(seconds / 60);
    const age = minutes >= 1440 ? t('reviewDays', { value: format.quantity(Math.floor(minutes / 1440)) })
      : minutes >= 60 ? t('reviewHours', { value: format.quantity(Math.floor(minutes / 60)) })
      : t('reviewMinutes', { value: format.quantity(minutes) });
    return <><strong className={dashboard?.overdue ? styles.alert : undefined}>
      {dashboard?.overdue && <>{t('reviewOverdue')} · </>}{age}</strong>
      <span className="secondary-line">{latest ? <>{t('reviewAction_' + latest.action)} · {format.dateTime(latest.createdAt)}</> : '—'}</span></>;
  };
  const actions = ({ dashboard, detail, receiptNo }: ReviewRow) => <RowMenu id={actionId(detail.id)}
    label={t('recordActions', { name: receiptNo })}>
    <DropdownMenu.Item asChild>
      <Link className="menu-item" to={receiptReviewPath(detail.warehouseId, detail.id)}>
        <Eye size={16} aria-hidden="true" />{t('viewReceipt')}
      </Link>
    </DropdownMenu.Item>
    {mode === 'owner' && dashboard && detail.status !== 'approved' && <DropdownMenu.Item className="menu-item"
      onSelect={() => setReassign({ ...dashboard, revision: detail.revision })}>
      <UserRoundCog size={16} aria-hidden="true" />{t(detail.assigneeId ? 'reviewReassignAction' : 'reviewAssignAction')}
    </DropdownMenu.Item>}
  </RowMenu>;
  const fields = [
    ...(mode === 'owner' ? [{ key: 'reviewWarehouse', render: (row: ReviewRow) => <bdi>{row.dashboard?.warehouseName}</bdi> }] : []),
    ...(mode === 'held' ? [{ key: 'reviewArrival', render: arrival }] : []),
    { key: 'reviewStatus', render: renderStatus },
    ...(mode !== 'held' ? [
      { key: 'reviewAssignee', render: assignee }, { key: 'reviewNextActor', render: nextActor },
      { key: 'reviewAgeAndAction', render: activity },
    ] : []),
    { key: 'reviewHeldCartons', render: (row: ReviewRow) => renderQuantity('held', row) },
    ...(mode !== 'held' ? [{ key: 'reviewReleasedCartons', render: (row: ReviewRow) => renderQuantity('released', row) }] : []),
  ];
  const columns: RecordColumn<ReviewRow>[] = [
    { id: 'reference', header: t('reviewReferences'), cell: ({ row }) => renderReference(row.original) },
    ...fields.map(({ key, render }): RecordColumn<ReviewRow> => ({
      id: key, header: t(key), cell: ({ row }) => render(row.original),
    })),
    ...(mode !== 'held' ? [{ id: 'actions', header: t('actions'),
      cell: ({ row }: { row: { original: ReviewRow } }) => actions(row.original) }] : []),
  ];

  const renderCards = (items: readonly ReviewRow[]) => <ul className={cardStyles.cards} aria-label={label}>
    {items.map(row => <li key={row.id}>
      <div className={cardStyles.heading}><div>{renderReference(row)}</div>{mode !== 'held' && actions(row)}</div>
      <dl className={cardStyles.metadata}>
        {fields.map(({ key, render }) => <div key={key}><dt>{t(key)}</dt><dd>{render(row)}</dd></div>)}
      </dl>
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
      columns={columns} label={label} footer={pager} renderCards={renderCards} /></div></QueryState>
      : <><RecordState state={onClear || list.hasNextPage ? 'noResults' : 'empty'}
        message={list.hasNextPage ? t('reviewNoPageMatches') : undefined} action={onClear} />{list.hasNextPage && pager}</>}
    {reassign && <ReviewReassignmentDialog key={reassign.id} review={reassign} returnFocus={() => document.getElementById(actionId(reassign.id))} onClose={() => setReassign(null)} />}
  </QueryState>;
}
