import { Camera, ChevronDown, History, KeyRound, LogIn, LogOut, MailCheck, Monitor, ShieldCheck, UserRound, type LucideIcon } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { type AccountAction, useAccountActivity } from '../../auth/account-security-api';
import { sessionDeviceName } from '../../auth/device-display';
import styles from './SettingsPage.module.css';

type ActivityDisplay = { label: string; icon: LucideIcon; context: string };

const activityDisplay: Record<AccountAction, ActivityDisplay> = {
  'user.created': { label: 'activityAccountCreated', icon: UserRound, context: 'account' },
  'user.updated': { label: 'activityAccountUpdated', icon: UserRound, context: 'account' },
  'profile.name_updated': { label: 'activityNameUpdated', icon: UserRound, context: 'activityProfileDetail' },
  'profile.photo_updated': { label: 'activityPhotoUpdated', icon: Camera, context: 'activityProfileDetail' },
  'profile.photo_removed': { label: 'activityPhotoRemoved', icon: Camera, context: 'activityProfileDetail' },
  'profile.email_verified': { label: 'activityEmailVerified', icon: MailCheck, context: 'signInSecurity' },
  'user.password_changed': { label: 'activityPasswordChanged', icon: KeyRound, context: 'signInSecurity' },
  'user.password_recovered': { label: 'activityPasswordRecovered', icon: KeyRound, context: 'signInSecurity' },
  'user.password_reset': { label: 'activityPasswordResetByOwner', icon: KeyRound, context: 'signInSecurity' },
  'auth.other_sessions_revoked': { label: 'activityOtherSessionsSignedOut', icon: Monitor, context: 'devicesTab' },
  'auth.mfa_enabled': { label: 'mfaEnabled', icon: ShieldCheck, context: 'signInSecurity' },
  'auth.mfa_replaced': { label: 'mfaReplacedActivity', icon: ShieldCheck, context: 'signInSecurity' },
  'auth.mfa_recovery_used': { label: 'mfaRecoveryActivity', icon: ShieldCheck, context: 'signInSecurity' },
  'auth.sign_in': { label: 'activitySignedIn', icon: LogIn, context: 'unknownDevice' },
  'auth.sign_out': { label: 'activitySignedOut', icon: LogOut, context: 'unknownDevice' },
  'auth.session_revoked': { label: 'activitySessionRevoked', icon: Monitor, context: 'devicesTab' },
};

const fallback: ActivityDisplay = { label: 'accountActivity', icon: History, context: 'account' };

export function AccountActivity() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const query = useAccountActivity();
  const events = query.data?.pages.flatMap(page => page.items) ?? [];
  type Activity = typeof events[number];
  function identity(event: Activity) {
    const { icon: Icon, label } = activityDisplay[event.kind] ?? fallback;
    return <div className={styles.activityEvent}>
      <span className={styles.activityIcon} aria-hidden="true"><Icon size={16} /></span>
      <strong>{t(label)}</strong>
    </div>;
  }
  const detail = (event: Activity) => <span className={styles.activityDetail}><bdi>
    {event.device?.browser || event.device?.platform
      ? sessionDeviceName(t, event.device) : t((activityDisplay[event.kind] ?? fallback).context)}
  </bdi></span>;
  const time = (event: Activity) => <time className={styles.activityTime} dateTime={event.occurredAt}>
    <bdi>{format.dateTime(event.occurredAt)}</bdi>
  </time>;
  const columns: RecordColumn<Activity>[] = [
    { id: 'event', header: t('activityEvent'), cell: ({ row }) => identity(row.original) },
    { id: 'details', header: t('activityDetails'), cell: ({ row }) => detail(row.original) },
    { id: 'time', header: t('activityWhen'), cell: ({ row }) => time(row.original) },
  ];

  return <section className={'surface ' + styles.activityPanel} aria-labelledby="account-activity-heading">
    <div className={styles.securityHeading}>
      <h2 id="account-activity-heading" className="panel-heading">{t('accountActivity')}</h2>
    </div>
    <QueryState query={query}>
      {events.length ? <DataTable records={events} columns={columns} label={t('accountActivity')} paginate={false}
        renderCards={rows => <ul className={styles.cards}>
          {rows.map(event => <li className={styles.activityCard} key={event.id}>
            {identity(event)}
            <div className={styles.activityCardDetails}>{detail(event)}{time(event)}</div>
          </li>)}
        </ul>}
        footer={query.hasNextPage && <div className={'table-footer ' + styles.activityFooter}>
          <button type="button" className="button" disabled={query.isFetching} onClick={() => void query.fetchNextPage()}>
            <ChevronDown size={16} aria-hidden="true" />
            {t(query.isFetchingNextPage ? 'loadingRecords' : 'loadMoreActivity')}
          </button>
        </div>} /> : <RecordState state="empty" message={t('noAccountActivity')} />}
    </QueryState>
  </section>;
}
