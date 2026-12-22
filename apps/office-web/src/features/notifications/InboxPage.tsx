import { reviewQueuePath } from '../receiving/reviews/review-paths';
import { useContext, useEffect, useState } from 'react';
import { useQueries, useQueryClient } from '@tanstack/react-query';
import { Bell, BellOff, BellRing, ChevronRight, CircleCheck, ClipboardList, Clock, Info, MessageSquareReply, PackageCheck, UserCheck } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link, useNavigate, useSearchParams } from 'react-router';
import { importDetailPath } from '../imports/imports-api';
import { installationUuid } from '../../app/installation-id';
import { authenticatedJson, currentSessionId, useSession } from '../../app/session';
import { useRecordFormat } from '../../shared/format-record';
import { QueryState } from '../../shared/ui/QueryState';
import { RecordState } from '../../shared/ui/RecordState';
import { getReceiptReview, receiptReviewPath } from '../receiving/reviews/review-api';
import { getNotification, inboxItems, markInboxItem, openNotification, useInbox } from './inbox-api';
import { BrowserAlertsContext } from './use-browser-alerts';
import styles from './Notifications.module.css';

const icons = {
  worker_document: ClipboardList, submitted: PackageCheck, returned: MessageSquareReply, replied: MessageSquareReply, approved: CircleCheck,
  reassigned: UserCheck, unread: BellRing, overdue: Clock,
};

export default function InboxPage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const format = useRecordFormat();
  const navigate = useNavigate();
  const cache = useQueryClient();
  const [params] = useSearchParams();
  const selected = params.get('notification');
  const unavailable = params.has('unavailable');
  const inbox = useInbox();
  const items = inboxItems(inbox.data?.pages);
  const warehouses = [...new Set(items.map(item => item.warehouseId))];
  const names = useQueries({ queries: warehouses.map(id => ({
    queryKey: ['warehouse', session?.user.tenantId, session?.user.id, id],
    queryFn: ({ signal }: { signal: AbortSignal }) => authenticatedJson<{ name: string }>('/warehouses/' + encodeURIComponent(id), { signal }),
  })) });
  const namesById = new Map(warehouses.map((id, i) => [id, names[i].isError ? undefined : names[i].data?.name]));
  const sessionId = session?.sessionId;
  const [loadFailed, setLoadFailed] = useState(false);
  const time = new Intl.DateTimeFormat(format.language, { timeStyle: 'short' });
  const date = new Intl.DateTimeFormat(format.language, { dateStyle: 'medium' });

  useEffect(() => {
    if (!selected || !sessionId) return;
    const abort = new AbortController();
    const current = () => currentSessionId() === sessionId && !abort.signal.aborted;
    const fallback = () => { if (current()) void navigate('/inbox?unavailable=1', { replace: true }); };
    void (async () => {
      if (!installationUuid.test(selected)) { fallback(); return; }
      try {
        const item = await getNotification(selected, abort.signal);
        if (!current()) return;
        let target: string;
        if (item.kind === 'worker_document' && item.fileId) {
          const file = await authenticatedJson<{ purpose: string; warehouseId: string }>('/files/' + item.fileId, { signal: abort.signal });
          if (file.warehouseId !== item.warehouseId) { fallback(); return; }
          target = '/imports?' + new URLSearchParams({ warehouseId: item.warehouseId, file: item.fileId });
          if (file.purpose === 'delivery_note') {
            const note = await authenticatedJson<{ importId: string | null; status: string }>('/delivery-notes/' + item.fileId, { signal: abort.signal });
            if (note.status === 'cancelled') { fallback(); return; }
            if (note.importId) target = importDetailPath(note.importId, item.warehouseId);
          }
        } else if (item.reviewId) {
          const review = await getReceiptReview(item.warehouseId, item.reviewId, abort.signal);
          if (item.issueId && !review.issues.some(issue => issue.id === item.issueId)) { fallback(); return; }
          target = receiptReviewPath(item.warehouseId, item.reviewId, item.issueId ?? undefined);
        } else { fallback(); return; }
        if (!current()) return;
        const opened = await openNotification(selected, abort.signal);
        if (!current()) return;
        markInboxItem(sessionId, opened);
        if (item.fileId) void cache.invalidateQueries({ queryKey: ['import-counts'] });
        void navigate(target, { replace: true, state: { openedFromInbox: true } });
      } catch { fallback(); }
    })();
    return () => abort.abort();
  }, [selected, sessionId, navigate, cache]);

  const today = new Date().toDateString();
  const yesterday = new Date();
  yesterday.setDate(yesterday.getDate() - 1);
  const groups = new Map<string, typeof items>();
  for (const item of items) {
    const day = new Date(item.createdAt).toDateString();
    const group = groups.get(day) ?? [];
    group.push(item);
    groups.set(day, group);
  }

  return <div className={styles.stack}>
    <div className="workspace-heading"><h1>{t('staffInbox')}</h1>
      <Link className="record-link" to={reviewQueuePath}><ClipboardList size={16} aria-hidden="true" /> {t('reviewQueue')}</Link>
    </div>
    {unavailable && <p role="status" className={styles.notice}><Info size={17} aria-hidden="true" />{t('staffUnavailable')}</p>}
    {selected && <p role="status" className={styles.notice}>{t('loadingRecords')}</p>}
    <div className={styles.columns}>
      <section className="surface workspace-panel" aria-label={t('staffInbox')}>
        <QueryState query={inbox}>
          {items.length === 0 && <RecordState state="empty" message={t('staffEmpty')} />}
          {[...groups].map(([day, items]) => <section key={day}>
            <h2 className={styles.group}>{day === today ? t('staffToday') : day === yesterday.toDateString()
              ? t('staffYesterday') : date.format(new Date(items[0].createdAt))}</h2>
            <ul className={styles.rows}>{items.map(item => {
              const Icon = icons[item.kind] ?? Bell;
              const when = time.format(new Date(item.createdAt));
              return <li className={styles.row} key={item.id} data-opened={Boolean(item.openedAt)}>
                <span className={styles.eventIcon} data-kind={item.kind}><Icon size={18} aria-hidden="true" /></span>
                <div><div className={styles.itemHeading}><strong>{t('staffKind_' + item.kind)}</strong>
                  <span className={styles.badge}>{t(item.openedAt ? 'staffOpened' : 'staffUnopened')}</span></div>
                  <span className="secondary-line"><bdi>{namesById.get(item.warehouseId) ?? t('reviewWarehouse')}</bdi></span></div>
                <div className={styles.rowAction}><time className="secondary-line" dateTime={item.createdAt}>{when}</time>
                  <Link className="record-link" to={'/inbox?notification=' + encodeURIComponent(item.id)}>{t(item.kind === 'worker_document' ? 'importOpenDocument' : 'staffOpenReview')}
                    <ChevronRight className="rtl-icon" size={15} aria-hidden="true" /></Link></div>
              </li>;
            })}</ul>
          </section>)}
          {loadFailed && <p className={styles.notice} role="alert">{t('loadFailed')}</p>}
          {inbox.hasNextPage && <footer className={styles.footer}>
            <button type="button" className="button" disabled={inbox.isFetching} onClick={() => {
              setLoadFailed(false);
              void inbox.fetchNextPage().then(result => setLoadFailed(result.isFetchNextPageError));
            }}>{t(inbox.isFetchingNextPage ? 'loadingRecords' : 'staffOlder')}</button>
          </footer>}
        </QueryState>
      </section>
      <BrowserAlerts />
    </div>
  </div>;
}

function BrowserAlerts() {
  const { t } = useTranslation();
  const alerts = useContext(BrowserAlertsContext);
  if (!alerts) return null;
  const Icon = alerts.status === 'blocked' ? BellOff : Bell;
  return <section className={'surface workspace-panel ' + styles.card}>
    <h2 className={styles.itemHeading}><Icon size={18} aria-hidden="true" />{t('staffBrowserTitle')}</h2>
    <span className={styles.badge} role="status">{t('staffPush_' + alerts.status)}</span>
    <p className="secondary-line">{t(alerts.status === 'preferences_off' ? 'staffPushPreferencesHelp' : alerts.status === 'blocked' ? 'staffPushBlockedHelp' : alerts.status === 'sign_in' ? 'staffPushSignInHelp' : 'staffBrowserHelp')}</p>
    {(alerts.status === 'off' || alerts.status === 'error') &&
      <button className="button button-primary" type="button" onClick={() => void alerts.enable()}><Bell size={16} aria-hidden="true" />{t('staffEnable')}</button>}
    {alerts.status === 'on' && <button className="button" type="button" onClick={() => void alerts.disable()}>{t('staffDisable')}</button>}
  </section>;
}
