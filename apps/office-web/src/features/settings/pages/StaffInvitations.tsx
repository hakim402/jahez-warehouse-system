import { useState } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { Mail, MailPlus, MailX, Send } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { currentSessionId, useSession } from '../../../app/session';
import { useRecordFormat } from '../../../shared/format-record';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { RowMenu } from '../../../shared/ui/RowMenu';
import { changeInvitation, invitationError, invitationKey, type Invitation, useInvitations } from '../invitations-api';
import { useAssignmentWarehouses } from '../settings-api';
import { InviteStaffDialog } from './InviteStaffDialog';
import styles from './AccessSettings.module.css';
import settingsStyles from './SettingsPage.module.css';

type Action = { row: Invitation; command: 'revoke' | 'resend' };

export function StaffInvitations() {
  const { t } = useTranslation();
  const format = useRecordFormat();
  const query = useInvitations();
  const { data: assignment } = useAssignmentWarehouses();
  const { session } = useSession();
  const sessionId = session?.sessionId;
  const cache = useQueryClient();
  const [creating, setCreating] = useState(false);
  const [action, setAction] = useState<Action>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();
  const [notice, setNotice] = useState<string>();
  const rows = query.data?.pages.flatMap(page => page.items) ?? [];
  const available = Boolean(query.data?.pages[0]?.emailAvailable);

  function refresh(result: Invitation) {
    if (currentSessionId() !== sessionId) return;
    void cache.invalidateQueries({ queryKey: invitationKey(sessionId) });
    setNotice(result.status === 'revoked' ? 'invitationRevokedNotice' :
      result.delivery === 'sent' ? 'invitationSentNotice' : result.delivery === 'failed' ? 'invitationDeliveryFailed' : 'invitationDelivery_pending');
  }

  async function submitAction() {
    if (!action || busy) return;
    setBusy(true);
    setError(undefined);
    try {
      refresh(await changeInvitation(action.row.id, action.command));
      setAction(undefined);
    } catch (failure) { setError(invitationError(failure)); }
    finally { setBusy(false); }
  }

  function commands(row: Invitation) {
    if (row.status !== 'pending') return null;
    function select(command: Action['command']) {
      setNotice(undefined); setError(undefined); setAction({ row, command });
    }
    return <RowMenu id={'invitation-actions-' + row.id} label={t('recordActions', { name: row.email })}>
      <DropdownMenu.Item className="menu-item" disabled={!available} onSelect={() => select('resend')}>
        <Send size={16} aria-hidden="true" />{t('resendInvitation')}
      </DropdownMenu.Item>
      <DropdownMenu.Item className="menu-item" data-danger onSelect={() => select('revoke')}>
        <MailX size={16} aria-hidden="true" />{t('revokeInvitation')}
      </DropdownMenu.Item>
    </RowMenu>;
  }

  const warehouseNames = (row: Invitation) => row.warehouseIds.map(id =>
    assignment?.warehouses.find(entry => entry.id === id)?.name ?? t('warehouseUnavailable')).join(' · ') || t('noWarehouseAccess');
  const status = (row: Invitation) => <div>
    <span className={styles.status} data-active={row.status === 'accepted'} data-pending={row.status === 'pending'} data-revoked={row.status === 'revoked'}>
      {t('invitationStatus_' + row.status)}
    </span>
    {row.status === 'pending' && <p className="secondary-line" data-delivery={row.delivery}>{t('invitationDelivery_' + row.delivery)}</p>}
  </div>;
  const expires = (row: Invitation) => format.dateTime(row.expiresAt);
  const columns: RecordColumn<Invitation>[] = [
    { id: 'email', header: t('invitationEmail'), cell: ({ row }) => <InvitationIdentity email={row.original.email} /> },
    { id: 'role', header: t('userRole'), cell: ({ row }) => t(row.original.role) },
    { id: 'warehouses', header: t('assignedWarehouses'), cell: ({ row }) => warehouseNames(row.original) },
    { id: 'status', header: t('status'), cell: ({ row }) => status(row.original) },
    { id: 'expires', header: t('invitationExpires'), cell: ({ row }) => expires(row.original) },
    { id: 'actions', header: t('actions'), cell: ({ row }) => commands(row.original) },
  ];
  const commandLabel = action?.command === 'revoke' ? 'revokeInvitation' : 'resendInvitation';

  return <section className="surface workspace-panel" aria-labelledby="staff-invitations-heading">
    <div className={styles.heading}>
      <div>
        <h2 id="staff-invitations-heading" tabIndex={-1}>{t('staffInvitations')}</h2>
        <p className="secondary-line">{t('staffInvitationsDescription')}</p>
      </div>
      <button type="button" className="button button-primary" disabled={!available} onClick={() => { setNotice(undefined); setCreating(true); }}>
        <MailPlus size={16} aria-hidden="true" />{t('inviteStaff')}
      </button>
    </div>
    <QueryState query={query}>
      {!available && <p className={styles.feedback} role="status">{t('invitationEmailUnavailable')}</p>}
      {notice && <p className={styles.feedback} role="status">{t(notice)}</p>}
      {rows.length ? <DataTable records={rows} columns={columns} label={t('staffInvitations')}
        renderCards={items => <ul className={styles.userCards}>{items.map(row => <li key={row.id}>
          <div className={styles.userCardDetails}><InvitationIdentity email={row.email} />
            <p className="secondary-line">{t(row.role)} · {warehouseNames(row)}</p>
            {status(row)}<p className="secondary-line">{t('invitationExpires')} · {expires(row)}</p>
          </div>{commands(row)}
        </li>)}</ul>} /> : <RecordState state="empty" />}
      {query.hasNextPage && <div className="table-footer">
        <button className="button" disabled={query.isFetching} onClick={() => void query.fetchNextPage()}>
          {t(query.isFetchingNextPage ? 'loadingRecords' : 'loadMoreInvitations')}
        </button>
      </div>}
    </QueryState>
    {creating && <InviteStaffDialog onClose={() => setCreating(false)} onSaved={result => { refresh(result); setCreating(false); }} />}
    {action && <OfficeDialog title={t(commandLabel)} icon={action.command === 'revoke' ? MailX : Send}
      className={settingsStyles.securityDialog} busy={busy} onClose={() => setAction(undefined)}
      returnFocus={() => document.getElementById('invitation-actions-' + action.row.id) ?? document.getElementById('staff-invitations-heading')}>
      <div className="office-dialog-body">
        <div className={styles.accountSummary}><Mail size={18} aria-hidden="true" />
          <strong><bdi>{action.row.email}</bdi></strong>
        </div>
        <p className={styles.note}>{t(action.command === 'revoke' ? 'revokeInvitationHelp' : 'resendInvitationHelp')}</p>
        {error && <p className="field-error" role="alert">{t(error)}</p>}
      </div>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={busy} onClick={() => setAction(undefined)}>{t('cancel')}</button>
        <button type="button" className={'button ' + (action.command === 'revoke' ? 'button-danger' : 'button-primary')}
          disabled={busy} onClick={() => void submitAction()}>{t(busy ? 'saving' : commandLabel)}</button>
      </div>
    </OfficeDialog>}
  </section>;
}

function InvitationIdentity({ email }: { email: string }) {
  return <div className={styles.identity}>
    <span className={styles.invitationIcon}><Mail size={16} aria-hidden="true" /></span>
    <strong><bdi>{email}</bdi></strong>
  </div>;
}
