import { LogOut, Monitor, PackageCheck, UserRound, UsersRound } from 'lucide-react';
import { useState } from 'react';
import { DropdownMenu } from 'radix-ui';
import { useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { Link, Navigate, useSearchParams } from 'react-router';
import { signOut, useSession } from '../../../app/session';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { LanguageMenu } from '../../../shared/ui/LanguageMenu';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { RowMenu } from '../../../shared/ui/RowMenu';
import { revokeOfficeSession, useOfficeSessions } from '../settings-api';
import { UsersAccessSettings } from './UsersAccessSettings';
import { ReceivingToleranceSettings } from './ReceivingToleranceSettings';
import { StaffReviewSettings } from '../../notifications/StaffReviewSettings';
import styles from './SettingsPage.module.css';

const sections = [
  { key: 'account', label: 'account', Icon: UserRound },
  { key: 'users', label: 'usersAccess', Icon: UsersRound },
  { key: 'receiving', label: 'receiving', Icon: PackageCheck },
] as const;

export default function SettingsPage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const [params] = useSearchParams();
  if (!session) return null;
  const owner = session.user.role === 'owner';
  const tab = params.get('tab');
  if (owner && tab === 'categories') return <Navigate to="/expenses/categories" replace />;
  if (owner && (tab === 'tolerances' || tab === 'receiving-notifications')) return <Navigate to="/settings?tab=receiving" replace />;
  const selected = owner && (tab === 'users' || tab === 'receiving') ? tab : 'account';

  return <>
    <div className="workspace-heading"><h1>{t('settings')}</h1></div>
    <div className={owner ? styles.layout : undefined}>
      {owner && <nav className={'surface ' + styles.navigation} aria-label={t('settings')}>
        {sections.map(({ key, label, Icon }) => <Link key={key} to={key === 'account' ? '/settings' : '/settings?tab=' + key}
          aria-current={selected === key ? 'page' : undefined}>
          <Icon size={17} aria-hidden="true" />{t(label)}
        </Link>)}
      </nav>}
      <div className={styles.content}>
        {selected === 'users' ? <UsersAccessSettings /> : selected === 'receiving' ? <>
          <ReceivingToleranceSettings />
          <StaffReviewSettings />
        </> : <AccountSettings />}
      </div>
    </div>
  </>;
}

function AccountSettings() {
  const { t } = useTranslation();
  const { session } = useSession();
  const format = useRecordFormat();
  const query = useOfficeSessions();
  const cache = useQueryClient();
  const [pending, setPending] = useState<string>();
  const [confirm, setConfirm] = useState<string>();
  const [error, setError] = useState(false);
  const sessions = query.data?.filter(item => Date.parse(item.expiresAt) > Date.now()) ?? [];
  type SessionRecord = typeof sessions[number];

  async function revoke(id: string) {
    if (pending) return;
    setPending(id); setError(false);
    try {
      await revokeOfficeSession(id);
      if (id === session?.sessionId) { await signOut(); return; }
      await cache.invalidateQueries({ queryKey: ['sessions'] });
      setConfirm(undefined);
    } catch { setError(true); } finally { setPending(undefined); }
  }
  const name = (item?: SessionRecord) => item?.deviceId || t('unknownDevice');
  const identity = (item: SessionRecord) => <div className={styles.device}>
    <Monitor size={18} aria-hidden="true" /><span><bdi>{name(item)}</bdi>
      {item.id === session?.sessionId && <span className={styles.current}>{t('currentSession')}</span>}
    </span>
  </div>;
  const actions = (item: SessionRecord) => <RowMenu id={'session-actions-' + item.id} label={t('recordActions', { name: name(item) })} disabled={Boolean(pending)}>
    <DropdownMenu.Item className="menu-item" data-danger onSelect={() => { setError(false); setConfirm(item.id); }}>
      <LogOut size={16} aria-hidden="true" />{t('signOut')}
    </DropdownMenu.Item>
  </RowMenu>;
  const columns: RecordColumn<SessionRecord>[] = [
    { id: 'device', header: t('device'), cell: ({ row }) => identity(row.original) },
    { id: 'created', header: t('signedIn'), cell: ({ row }) => format.dateTime(row.original.createdAt) },
    { id: 'lastActive', header: t('lastActive'), cell: ({ row }) => format.dateTime(row.original.lastUsedAt) },
    { id: 'actions', header: t('actions'), cell: ({ row }) => actions(row.original) },
  ];
  return <>
    <section className={'surface ' + styles.account}>
      <h2 className="sr-only">{t('myAccount')}</h2>
      <div className={styles.device}><span className={styles.avatar}><UserRound size={22} aria-hidden="true" /></span>
        <div><strong>{session?.user.name}</strong><p className="muted-text">{session && t(session.user.role)}</p></div>
      </div>
      <div className={styles.language}><span>{t('language')}</span><LanguageMenu /></div>
    </section>
    <section className="surface workspace-panel"><h2 className="panel-heading">{t('activeSessions')}</h2>
      <QueryState query={query}>{sessions.length
        ? <DataTable records={sessions} columns={columns} label={t('activeSessions')}
            renderCards={items => <ul className={styles.cards}>{items.map(item => <li key={item.id}>
              <div>{identity(item)}<p className="secondary-line">{t('signedIn')} · {format.dateTime(item.createdAt)}</p>
                <p className="secondary-line">{t('lastActive')} · {format.dateTime(item.lastUsedAt)}</p></div>
              {actions(item)}
            </li>)}</ul>} />
        : <RecordState state="empty" />}</QueryState>
    </section>
    {confirm && <OfficeDialog title={t('confirmSessionSignOut')} busy={Boolean(pending)}
      onClose={() => setConfirm(undefined)} returnFocus={() => document.getElementById('session-actions-' + confirm)}>
      <div className="office-dialog-body">
        <strong>{name(sessions.find(item => item.id === confirm))}</strong>
        {error && <p className="field-error" role="alert">{t('sessionRevokeFailed')}</p>}
      </div>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={Boolean(pending)} onClick={() => setConfirm(undefined)}>{t('cancel')}</button>
        <button type="button" className="button button-danger" disabled={Boolean(pending)} onClick={() => void revoke(confirm)}>
          {t(pending ? 'saving' : 'signOut')}
        </button>
      </div>
    </OfficeDialog>}
  </>;
}
