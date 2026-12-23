import { ArrowRight, Bell } from 'lucide-react';
import { Popover } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router';
import { useWorkspace } from '../../app/workspace-preferences';
import { useRecordFormat } from '../../shared/format-record';
import { RecordState } from '../../shared/ui/RecordState';
import { inboxItems, useNotificationAction, type useInbox } from './inbox-api';
import { MarkAllReadButton } from './MarkAllReadButton';
import { messageLabel, noticeIcons, notificationPath } from './notification-presentation';
import styles from './Notifications.module.css';

export function NotificationBell({ inbox }: { inbox: ReturnType<typeof useInbox> }) {
  const { t, i18n } = useTranslation();
  const format = useRecordFormat();
  const workspace = useWorkspace();
  const action = useNotificationAction();
  const recent = inboxItems(inbox.data?.pages).slice(0, 4);
  const count = inbox.data?.pages[0]?.unreadCount ?? 0;
  const number = new Intl.NumberFormat(i18n.resolvedLanguage);
  return <Popover.Root onOpenChange={open => { if (open) action.reset(); }}>
    <Popover.Trigger data-notification-bell className={'icon-button ' + styles.bell}
      aria-label={t(count ? 'staffBellUnread' : 'staffNotifications', { count })}>
      <Bell size={21} aria-hidden="true" />
      {count > 0 && <span className={styles.count} aria-hidden="true">{count > 99 ? number.format(99) + '+' : number.format(count)}</span>}
    </Popover.Trigger>
    <Popover.Portal>
      <Popover.Content aria-label={t('staffNotifications')} className={styles.peek} dir={i18n.dir()} align="end" sideOffset={8} collisionPadding={10}>
        <header className={styles.peekHeading}><h2>{t('staffNotifications')}</h2>
          <MarkAllReadButton disabled={!count} pending={action.isPending} onClick={() => action.mutate({ kind: 'readAll' })} />
        </header>
        <div className={styles.peekBody}>
          {action.isError && <p className={styles.notice} role="alert">{t('staffActionFailed')}</p>}
          {inbox.isError ? <RecordState state="error" action={() => { void inbox.refetch(); }} /> :
            inbox.isPending ? <RecordState state="loading" /> :
            !recent.length ? <RecordState state="empty" message={t('staffEmpty')} /> :
            <ul className={styles.rows}>{recent.map(item => {
              const Icon = noticeIcons[item.kind] ?? Bell;
              const warehouse = workspace.data?.warehouses.find(row => row.id === item.warehouseId)?.name;
              return <li key={item.id} data-opened={Boolean(item.openedAt)}>
                <Popover.Close asChild><Link to={notificationPath(item.id)} className={styles.peekLink}>
                  <span className={styles.eventIcon} data-kind={item.kind}><Icon size={17} aria-hidden="true" /></span>
                  <span><strong><bdi>{messageLabel(item, t('staffKind_' + item.kind))}</bdi></strong>
                    {!item.openedAt && <span className={styles.dot} aria-label={t('staffUnopened')} role="img" />}
                    <small><bdi>{[item.senderName, warehouse ?? t('reviewWarehouse')].filter(Boolean).join(' · ')}</bdi></small>
                  </span>
                  <time className={styles.stamp} dateTime={item.createdAt}>{format.dateTime(item.createdAt)}</time>
                </Link></Popover.Close>
              </li>;
            })}</ul>}
        </div>
        <footer className={styles.peekFooter}>
          <Popover.Close asChild><Link className="record-link" to="/inbox">
            {t('staffViewAll')} <ArrowRight className="rtl-icon" size={16} aria-hidden="true" />
          </Link></Popover.Close>
        </footer>
      </Popover.Content>
    </Popover.Portal>
  </Popover.Root>;
}
