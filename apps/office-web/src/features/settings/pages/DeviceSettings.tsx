import { LogOut, Monitor, Smartphone, Tablet } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useRef, useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { currentSessionId, signOut, useSession } from '../../../app/session';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { RowMenu } from '../../../shared/ui/RowMenu';
import {
  type OfficeSession, accountActivityKey, officeSessionsKey, revokeOfficeSession,
  revokeOtherOfficeSessions, useOfficeSessions,
} from '../../auth/account-security-api';
import { sessionDeviceName } from '../../auth/device-display';
import styles from './SettingsPage.module.css';

type Confirmation = { kind: 'otherSessions' } | { kind: 'singleSession'; item: OfficeSession };

export function DeviceSettings() {
  const { t } = useTranslation();
  const { session } = useSession();
  const format = useRecordFormat();
  const query = useOfficeSessions();
  const cache = useQueryClient();
  const bulkButton = useRef<HTMLButtonElement>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const [confirm, setConfirm] = useState<Confirmation>();
  const [pending, setPending] = useState(false);
  const [error, setError] = useState(false);
  const [revokedCount, setRevokedCount] = useState<number>();
  const sessions = query.data ?? [];
  const hasOtherSessions = sessions.some(item => item.id !== session?.sessionId);
  const bulk = confirm?.kind === 'otherSessions';

  function showConfirmation(next: Confirmation) {
    setError(false);
    setRevokedCount(undefined);
    setConfirm(next);
  }

  async function revoke() {
    if (!confirm || pending || !session) return;
    const sessionId = session.sessionId;
    setPending(true);
    setError(false);
    try {
      let count: number | undefined;
      if (confirm.kind === 'otherSessions') {
        count = (await revokeOtherOfficeSessions()).revokedCount;
      } else {
        const { id } = confirm.item;
        await revokeOfficeSession(id);
        if (id === sessionId) {
          if (currentSessionId() === sessionId) await signOut();
          return;
        }
      }
      if (currentSessionId() !== sessionId) return;
      await Promise.all([
        cache.invalidateQueries({ queryKey: officeSessionsKey(sessionId) }),
        cache.invalidateQueries({ queryKey: accountActivityKey(sessionId) }),
      ]);
      setRevokedCount(count);
      setConfirm(undefined);
    } catch {
      setError(true);
    } finally {
      setPending(false);
    }
  }

  function returnFocus() {
    if (confirm?.kind === 'singleSession') {
      const action = document.getElementById('session-actions-' + confirm.item.id);
      if (action) return action;
    }
    return bulkButton.current && !bulkButton.current.disabled ? bulkButton.current : heading.current;
  }

  const identity = (item: OfficeSession) => {
    const platform = item.device?.platform;
    const Icon = platform === 'ipad' ? Tablet : platform === 'android' || platform === 'iphone' ? Smartphone : Monitor;
    return <div className={styles.device}>
      <Icon size={18} aria-hidden="true" />
      <span><bdi>{sessionDeviceName(t, item.device)}</bdi>
        {item.id === session?.sessionId && <span className={styles.current}>{t('currentSession')}</span>}
      </span>
    </div>;
  };
  const actions = (item: OfficeSession) => <RowMenu id={'session-actions-' + item.id}
    label={t('recordActions', { name: sessionDeviceName(t, item.device) })} disabled={pending}>
    <DropdownMenu.Item className="menu-item" data-danger onSelect={() => showConfirmation({ kind: 'singleSession', item })}>
      <LogOut size={16} aria-hidden="true" />{t('signOut')}
    </DropdownMenu.Item>
  </RowMenu>;
  const lastActive = (item: OfficeSession) => format.dateTime(item.lastUsedAt ?? item.createdAt);
  const columns: RecordColumn<OfficeSession>[] = [
    { id: 'device', header: t('device'), cell: ({ row }) => identity(row.original) },
    { id: 'created', header: t('signedIn'), cell: ({ row }) => format.dateTime(row.original.createdAt) },
    { id: 'lastActive', header: t('lastActive'), cell: ({ row }) => lastActive(row.original) },
    { id: 'actions', header: t('actions'), cell: ({ row }) => actions(row.original) },
  ];

  return <section className="surface workspace-panel" aria-labelledby="account-devices-heading">
    <div className={styles.securityHeading}>
      <h2 id="account-devices-heading" className="panel-heading" ref={heading} tabIndex={-1}>{t('activeSessions')}</h2>
      {hasOtherSessions && <button ref={bulkButton} className="button" type="button" disabled={pending}
        onClick={() => showConfirmation({ kind: 'otherSessions' })}>
        <LogOut size={16} aria-hidden="true" />{t('signOutOtherSessions')}
      </button>}
    </div>
    {revokedCount !== undefined && <p className={'muted-text ' + styles.securityStatus} role="status">
      {revokedCount ? t('otherSessionsSignedOut', { count: revokedCount }) : t('noOtherSessions')}
    </p>}
    <QueryState query={query}>{sessions.length
      ? <DataTable records={sessions} columns={columns} label={t('activeSessions')}
          renderCards={items => <ul className={styles.cards}>{items.map(item => <li key={item.id}>
            <div>
              {identity(item)}
              <p className="secondary-line">{t('signedIn')} · {format.dateTime(item.createdAt)}</p>
              <p className="secondary-line">{t('lastActive')} · {lastActive(item)}</p>
            </div>
            {actions(item)}
          </li>)}</ul>} />
      : <RecordState state="empty" />}</QueryState>
    {confirm && <OfficeDialog title={t(bulk ? 'confirmOtherSessionsSignOut' : 'confirmSessionSignOut')} busy={pending}
      onClose={() => setConfirm(undefined)} returnFocus={returnFocus}>
      <div className="office-dialog-body">
        {confirm.kind === 'otherSessions' ? <p>{t('signOutOtherSessionsHelp')}</p> :
          <strong><bdi>{sessionDeviceName(t, confirm.item.device)}</bdi></strong>}
        {error && <p className="field-error" role="alert">{t(bulk ? 'otherSessionsFailed' : 'sessionRevokeFailed')}</p>}
      </div>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={pending} onClick={() => setConfirm(undefined)}>{t('cancel')}</button>
        <button type="button" className="button button-danger" disabled={pending} onClick={() => void revoke()}>
          {t(pending ? 'saving' : bulk ? 'signOutOtherSessions' : 'signOut')}
        </button>
      </div>
    </OfficeDialog>}
  </section>;
}
