import { useContext, useEffect, useState } from 'react';
import { useQueries, useQueryClient } from '@tanstack/react-query';
import { Bell, BellOff, Check, Info, Mail, Send, Trash2 } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { Link, useNavigate, useOutletContext, useSearchParams } from 'react-router';
import type { ActiveWarehouse } from '../../app/use-active-warehouse';
import { warehouseBookmark } from '../../app/workspace-routes';
import { getOfficeDispatch } from '../dispatch/dispatch-api';
import { importDetailPath } from '../imports/imports-api';
import { installationUuid } from '../../app/installation-id';
import { authenticatedJson, currentSessionId, useSession } from '../../app/session';
import { useRecordFormat } from '../../shared/format-record';
import { OfficeDialog } from '../../shared/ui/OfficeDialog';
import { RowMenu } from '../../shared/ui/RowMenu';
import { QueryState } from '../../shared/ui/QueryState';
import { RecordState } from '../../shared/ui/RecordState';
import { getReceiptReview, receiptReviewPath } from '../receiving/reviews/review-api';
import { getNotification, inboxItems, inboxKey, markInboxItem, openNotification, useInbox, useNotificationAction,
  useSentNotifications, type StaffNotification } from './inbox-api';
import { ComposeNotification } from './ComposeNotification';
import { MarkAllReadButton } from './MarkAllReadButton';
import { messageLabel, noticeIcons, notificationPath } from './notification-presentation';
import { BrowserAlertsContext } from './use-browser-alerts';
import styles from './Notifications.module.css';

const views = ['all', 'unread', 'sent'] as const;
type View = typeof views[number];
const menuId = (id: string) => 'staff-actions-' + id;
type MessageDetail = { title: string; body: string; by?: string | null; sent?: boolean };

export default function InboxPage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const format = useRecordFormat();
  const navigate = useNavigate();
  const cache = useQueryClient();
  const [params] = useSearchParams();
  const selected = params.get('notification');
  const unavailable = params.has('unavailable');
  const [view, setView] = useState<View>('all');
  const [composing, setComposing] = useState(false);
  const [sentNotice, setSentNotice] = useState(false);
  const [deleting, setDeleting] = useState<StaffNotification>();
  const [message, setMessage] = useState<MessageDetail>();
  const all = useInbox();
  const unread = useInbox('unread', view === 'unread');
  const sent = useSentNotifications(view === 'sent');
  const inbox = view === 'unread' ? unread : all;
  const items = inboxItems(inbox.data?.pages);
  const sentItems = [...new Map(sent.data?.pages.flatMap(page => page.items.map(item => [item.id, item] as const)) ?? []).values()];
  const warehouses = [...new Set((view === 'sent' ? sentItems : items).map(item => item.warehouseId))];
  const names = useQueries({ queries: warehouses.map(id => ({
    queryKey: ['warehouse', session?.user.tenantId, session?.user.id, id],
    queryFn: ({ signal }: { signal: AbortSignal }) => authenticatedJson<{ name: string }>('/warehouses/' + encodeURIComponent(id), { signal }),
  })) });
  const namesById = new Map(warehouses.map((id, i) => [id, names[i].isError ? undefined : names[i].data?.name]));
  const sessionId = session?.sessionId;
  const activeList = view === 'sent' ? sent : inbox;
  const [loadFailed, setLoadFailed] = useState(false);
  const action = useNotificationAction();
  const activeWarehouse = useOutletContext<ActiveWarehouse | undefined>()?.warehouse?.id;
  const time = new Intl.DateTimeFormat(format.language, { timeStyle: 'short' });
  const date = new Intl.DateTimeFormat(format.language, { dateStyle: 'medium' });

  function changeView(next: View) {
    action.reset();
    setLoadFailed(false);
    setSentNotice(false);
    setView(next);
  }
  function closeDelete() { action.reset(); setDeleting(undefined); }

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
        if (item.kind === 'message') {
          const opened = await openNotification(item.id, abort.signal, true);
          if (!current()) return;
          markInboxItem(sessionId, opened);
          void cache.invalidateQueries({ queryKey: inboxKey(sessionId) });
          setMessage({ title: opened.subject ?? t('staffKind_message'), body: opened.message ?? '', by: opened.senderName });
          void navigate('/inbox', { replace: true });
          return;
        }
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
        } else if (item.kind === 'dispatch' && item.dispatchId) {
          await getOfficeDispatch(item.warehouseId, item.dispatchId, abort.signal);
          target = warehouseBookmark('/dispatch/' + encodeURIComponent(item.dispatchId), item.warehouseId);
        } else if (item.reviewId) {
          const review = await getReceiptReview(item.warehouseId, item.reviewId, abort.signal);
          if (item.issueId && !review.issues.some(issue => issue.id === item.issueId)) { fallback(); return; }
          target = receiptReviewPath(item.warehouseId, item.reviewId, item.issueId ?? undefined);
        } else { fallback(); return; }
        if (!current()) return;
        const opened = await openNotification(selected, abort.signal);
        if (!current()) return;
        markInboxItem(sessionId, opened);
        void cache.invalidateQueries({ queryKey: inboxKey(sessionId) });
        if (item.fileId) void cache.invalidateQueries({ queryKey: ['import-counts'] });
        void navigate(target, { replace: true, state: { openedFromInbox: true } });
      } catch { fallback(); }
    })();
    return () => abort.abort();
  }, [selected, sessionId, navigate, cache, t]);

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

  const warehouse = (id: string) => namesById.get(id) ?? t('reviewWarehouse');
  const owner = session?.user.role === 'owner';
  return <div className={styles.stack}>
    <div className="workspace-heading"><h1>{t('staffNotifications')}</h1>
      <button type="button" className="button button-primary" onClick={() => { setSentNotice(false); setComposing(true); }}>
        <Send size={16} aria-hidden="true" />{t('staffSendNotification')}
      </button>
    </div>
    {unavailable && <p role="status" className={styles.notice}><Info size={17} aria-hidden="true" />{t('staffUnavailable')}</p>}
    {selected && <p role="status" className={styles.notice}>{t('loadingRecords')}</p>}
    {sentNotice && <p role="status" className={styles.success}><Check size={17} aria-hidden="true" />{t('staffMessageSent')}</p>}
    {action.isError && !deleting && <p role="alert" className={styles.notice}>{t('staffActionFailed')}</p>}
    <div className={styles.columns}>
      <section className="surface workspace-panel" aria-label={t('staffInbox')}>
        <div className={styles.toolbar}>
          <div className="list-tab-group" role="group" aria-label={t('staffNotifications')}>
            {views.map(key => <button key={key} type="button" aria-pressed={view === key} onClick={() => changeView(key)}>
              {t(`staffView_${key}`)}
            </button>)}
          </div>
          {view !== 'sent' && <MarkAllReadButton disabled={!all.data?.pages[0]?.unreadCount} pending={action.isPending}
            onClick={() => action.mutate({ kind: 'readAll' })} />}
        </div>
        {view === 'sent' ? <QueryState query={sent}>
          {!sentItems.length ? <RecordState state="empty" message={t('staffSentEmpty')} /> :
            <ul className={styles.rows}>{sentItems.map(item => <li className={styles.row} key={item.id}>
              <span className={styles.eventIcon} data-kind="message"><Mail size={18} aria-hidden="true" /></span>
              <div><button className={styles.subjectButton} type="button" onClick={() => setMessage({
                title: item.subject, by: item.recipientName, body: item.message, sent: true,
              })}><bdi>{item.subject}</bdi></button>
                <span className="secondary-line"><bdi>{t('staffSentTo', { name: item.recipientName })} · {warehouse(item.warehouseId)}</bdi></span>
              </div>
              <time className={styles.stamp} dateTime={item.createdAt}>{format.dateTime(item.createdAt)}</time>
            </li>)}</ul>}
        </QueryState> : <QueryState query={inbox}>
          {!items.length && <RecordState state="empty" message={t(view === 'unread' ? 'staffUnreadEmpty' : 'staffEmpty')} />}
          {[...groups].map(([day, items]) => <section key={day}>
            <h2 className={styles.group}>{day === today ? t('staffToday') : day === yesterday.toDateString()
              ? t('staffYesterday') : date.format(new Date(items[0].createdAt))}</h2>
            <ul className={styles.rows}>{items.map(item => {
              const Icon = noticeIcons[item.kind] ?? Bell;
              const title = messageLabel(item, t('staffKind_' + item.kind));
              return <li className={styles.row} key={item.id} data-opened={Boolean(item.openedAt)}>
                <span className={styles.eventIcon} data-kind={item.kind}><Icon size={18} aria-hidden="true" /></span>
                <div><div className={styles.itemHeading}>
                  <Link className={styles.subjectButton} to={notificationPath(item.id)}><bdi>{title}</bdi></Link>
                  {!item.openedAt && <span className={styles.dot} role="img" aria-label={t('staffUnopened')} />}
                </div>
                  <span className="secondary-line"><bdi>{[item.senderName, warehouse(item.warehouseId)].filter(Boolean).join(' · ')}</bdi></span>
                </div>
                <div className={styles.rowAction}>
                  <time className={styles.stamp} dateTime={item.createdAt}>{time.format(new Date(item.createdAt))}</time>
                  {(!item.openedAt || owner) && <RowMenu id={menuId(item.id)} label={t('recordActions', { name: title })}>
                    {!item.openedAt && <DropdownMenu.Item className="menu-item" disabled={action.isPending}
                      onSelect={() => action.mutate({ kind: 'read', item })}><Check size={16} aria-hidden="true" />{t('staffMarkRead')}</DropdownMenu.Item>}
                    {owner && <DropdownMenu.Item className="menu-item" data-danger onSelect={() => { action.reset(); setDeleting(item); }}>
                      <Trash2 size={16} aria-hidden="true" />{t('staffDeleteNotification')}
                    </DropdownMenu.Item>}
                  </RowMenu>}
                </div>
              </li>;
            })}</ul>
          </section>)}
        </QueryState>}
        {loadFailed && <p className={styles.notice} role="alert">{t('loadFailed')}</p>}
        {activeList.hasNextPage && <footer className={styles.footer}>
          <button type="button" className="button" disabled={activeList.isFetching} onClick={() => {
            setLoadFailed(false);
            void activeList.fetchNextPage().then(result => setLoadFailed(result.isFetchNextPageError));
          }}>{t(activeList.isFetchingNextPage ? 'loadingRecords' : 'staffOlder')}</button>
        </footer>}
      </section>
      <BrowserAlerts />
    </div>
    {composing && <ComposeNotification initialWarehouseId={activeWarehouse} onClose={() => setComposing(false)}
      onSent={() => { setComposing(false); changeView('sent'); setSentNotice(true); }} />}
    {message && <OfficeDialog title={message.title} icon={Mail} onClose={() => setMessage(undefined)}>
      <div className="office-dialog-body">
        {message.by && <p className="secondary-line"><bdi>{message.sent ? t('staffSentTo', { name: message.by }) : message.by}</bdi></p>}
        <p className={styles.messageBody}><bdi>{message.body}</bdi></p>
      </div>
      <div className="office-dialog-actions"><button className="button" type="button" onClick={() => setMessage(undefined)}>{t('close')}</button></div>
    </OfficeDialog>}
    {deleting && <OfficeDialog title={t('staffDeleteNotification')} icon={Trash2} onClose={closeDelete} busy={action.isPending}
      returnFocus={() => document.getElementById(menuId(deleting.id))}>
      <div className="office-dialog-body">
        <strong><bdi>{messageLabel(deleting, t('staffKind_' + deleting.kind))}</bdi></strong>
        <p>{t('staffDeleteHelp')}</p>
        {action.isError && <p className="field-error" role="alert">{t('staffActionFailed')}</p>}
      </div>
      <div className="office-dialog-actions">
        <button className="button" type="button" onClick={closeDelete} disabled={action.isPending}>{t('cancel')}</button>
        <button className="button button-danger" type="button" disabled={action.isPending}
          onClick={() => action.mutate({ kind: 'dismiss', item: deleting }, { onSuccess: () => setDeleting(undefined) })}>
          {t('staffDeleteNotification')}
        </button>
      </div>
    </OfficeDialog>}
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
