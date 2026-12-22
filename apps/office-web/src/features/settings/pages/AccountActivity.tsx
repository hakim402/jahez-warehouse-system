import { useTranslation } from 'react-i18next';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { type AccountAction, useAccountActivity } from '../../auth/account-security-api';
import { sessionDeviceName } from '../../auth/device-display';
import styles from './SettingsPage.module.css';

const activityLabels: Record<AccountAction, string> = {
  'user.created': 'activityAccountCreated',
  'user.updated': 'activityAccountUpdated',
  'profile.name_updated': 'activityNameUpdated',
  'profile.photo_updated': 'activityPhotoUpdated',
  'profile.photo_removed': 'activityPhotoRemoved',
  'profile.email_verified': 'activityEmailVerified',
  'user.password_changed': 'activityPasswordChanged',
  'user.password_recovered': 'activityPasswordRecovered',
  'user.password_reset': 'activityPasswordResetByOwner',
  'auth.other_sessions_revoked': 'activityOtherSessionsSignedOut',
  'auth.mfa_enabled': 'mfaEnabled',
  'auth.mfa_replaced': 'mfaReplacedActivity',
  'auth.mfa_recovery_used': 'mfaRecoveryActivity',
  'auth.sign_in': 'activitySignedIn',
  'auth.sign_out': 'activitySignedOut',
  'auth.session_revoked': 'activitySessionRevoked',
};

export function AccountActivity() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const query = useAccountActivity();
  const events = query.data?.pages.flatMap(page => page.items) ?? [];
  type Activity = typeof events[number];
  const eventName = (event: Activity) => t(activityLabels[event.kind] ?? 'accountActivity');
  const device = (event: Activity) => event.device && sessionDeviceName(t, event.device);
  const time = (event: Activity) => <time dateTime={event.occurredAt}>{format.dateTime(event.occurredAt)}</time>;
  const columns: RecordColumn<Activity>[] = [
    { id: 'event', header: t('activityEvent'), cell: ({ row }) => <strong>{eventName(row.original)}</strong> },
    { id: 'details', header: t('activityDetails'), cell: ({ row }) => device(row.original) ?? '—' },
    { id: 'time', header: t('activityWhen'), cell: ({ row }) => time(row.original) },
  ];

  return <section className="surface" aria-labelledby="account-activity-heading">
    <h2 id="account-activity-heading" className="panel-heading">{t('accountActivity')}</h2>
    <QueryState query={query}>
      {events.length ? <DataTable records={events} columns={columns} label={t('accountActivity')} paginate={false}
        renderCards={rows => <ul className={styles.cards}>
          {rows.map(event => <li className={styles.activityCard} key={event.id}>
            <strong>{eventName(event)}</strong>
            {event.device && <span className="secondary-line">{device(event)}</span>}
            {time(event)}
          </li>)}
        </ul>}
        footer={query.hasNextPage && <div className="table-footer">
          <button type="button" className="button" disabled={query.isFetching} onClick={() => void query.fetchNextPage()}>
            {t(query.isFetchingNextPage ? 'loadingRecords' : 'loadMoreActivity')}
          </button>
        </div>} /> : <RecordState state="empty" />}
    </QueryState>
  </section>;
}
