import { useCallback, useDeferredValue, useMemo, useState } from 'react';
import { KeyRound, ListFilter as StatusIcon, Pencil, Shield, Plus, UserRoundCheck, UserRoundX } from 'lucide-react';
import { DropdownMenu } from 'radix-ui';
import { useTranslation } from 'react-i18next';
import { useSession } from '../../../app/session';
import { DataTable, type RecordColumn } from '../../../shared/ui/DataTable';
import { ListFilter, ListFilterBar, ListSearch } from '../../../shared/ui/ListFilterBar';
import { ClearFilters } from '../../../shared/ui/ListControls';
import { RowMenu } from '../../../shared/ui/RowMenu';
import { QueryState } from '../../../shared/ui/QueryState';
import { RecordState } from '../../../shared/ui/RecordState';
import { ProfileAvatar } from '../../auth/ProfileAvatar';
import { useAssignmentWarehouses, useManagedUsers, type ManagedUser } from '../settings-api';
import { StaffInvitations } from './StaffInvitations';
import { UserAccessDialog, type UserAction } from './UserAccessDialog';
import styles from './AccessSettings.module.css';

export function UsersAccessSettings() {
  const { t, i18n } = useTranslation();
  const { session } = useSession();
  const [search, setSearch] = useState('');
  const deferredSearch = useDeferredValue(search.trim());
  const [role, setRole] = useState('');
  const [active, setActive] = useState('');
  const [action, setAction] = useState<UserAction>();
  const [saved, setSaved] = useState(false);
  const query = useManagedUsers({ search: deferredSearch, role, active });
  const warehouses = useAssignmentWarehouses();
  const records = useMemo(() => [...new Map(query.data?.pages.flatMap(page => page.users).map(user => [user.id, user]) ?? []).values()], [query.data]);
  const names = useMemo(() => new Map(warehouses.data?.warehouses.map(warehouse => [warehouse.id, warehouse.name])), [warehouses.data]);
  const filtered = Boolean(search || role || active);
  const clear = () => { setSearch(''); setRole(''); setActive(''); };
  const open = useCallback((action: UserAction) => { setSaved(false); setAction(action); }, []);
  const columns = useMemo<RecordColumn<ManagedUser>[]>(() => [
    { id: 'user', header: t('name'), cell: ({ row }) => userIdentity(row.original) },
    { id: 'role', header: t('userRole'), cell: ({ row }) => <span className={styles.badge}>{t(row.original.role)}</span> },
    { id: 'warehouses', header: t('assignedWarehouses'), cell: ({ row }) => <div className={styles.warehouses}>{row.original.warehouseIds.length ? row.original.warehouseIds.map(id => <span className={styles.badge} key={id}><bdi>{names.get(id) ?? t('warehouseUnavailable')}</bdi></span>) : <span className="muted-text">{t('noWarehouseAccess')}</span>}</div> },
    { id: 'status', header: t('status'), cell: ({ row }) => userStatus(row.original.active, t) },
    { id: 'actions', header: t('actions'), cell: ({ row: { original: user } }) => userMenu(user, session?.user.id, open, t) },
  ], [names, open, session?.user.id, t]);
  return <>
  <section className="surface" aria-labelledby="users-access-heading">
    <div className={styles.heading}>
      <h2 id="users-access-heading">{t('usersAccess')}</h2>
      <button type="button" className="button button-primary" data-user-action="create" onClick={() => open({ mode: 'create' })}>
        <Plus size={16} aria-hidden="true" />{t('addUser')}
      </button>
    </div>
    <ListFilterBar>
      <ListSearch label={t('userSearch')} value={search} onChange={setSearch} />
      <ListFilter icon={Shield} label={t('userRole')} value={role} onChange={setRole}
        options={[{ value: '', label: t('allRoles') }, ...['owner', 'trader', 'worker'].map(value => ({ value, label: t(value) }))]} />
      <ListFilter icon={StatusIcon} label={t('status')} value={active} onChange={setActive}
        options={[{ value: '', label: t('allStatuses') }, { value: 'true', label: t('active') }, { value: 'false', label: t('inactive') }]} />
      {filtered && <ClearFilters onClear={clear} />}
    </ListFilterBar>
    {saved && <p role="status" className={styles.feedback}>{t('userSaved')}</p>}
    {warehouses.isError && <p className="query-warning" role="alert">{t('warehouseUnavailable')} <button className="button" onClick={() => void warehouses.refetch()}>{t('retry')}</button></p>}
    <div className={styles.table}><QueryState query={query}>{records.length ? <DataTable key={[deferredSearch, role, active].join('|')} records={records} columns={columns} label={t('usersAccess')}
      renderCards={items => <ul className={styles.userCards}>{items.map(user => <li key={user.id}>
        <div className={styles.userCardDetails}>{userIdentity(user)}
          <div className={styles.cardMeta}><span className={styles.badge}>{t(user.role)}</span>{userStatus(user.active, t)}</div>
          <p className="secondary-line">{user.warehouseIds.length > 0
            ? user.warehouseIds.map(id => names.get(id) ?? t('warehouseUnavailable')).join(' · ') : t('noWarehouseAccess')}</p>
        </div>{userMenu(user, session?.user.id, open, t)}
      </li>)}</ul>} /> : <RecordState state={filtered ? 'noResults' : 'empty'} action={filtered ? clear : undefined} />}</QueryState></div>
    {query.hasNextPage && <div className="table-footer"><span>{t('loadedUsers', { value: new Intl.NumberFormat(i18n.resolvedLanguage).format(records.length) })}</span><button className="button" disabled={query.isFetchingNextPage} onClick={() => void query.fetchNextPage()}>{t(query.isFetchingNextPage ? 'loadingRecords' : 'loadMoreUsers')}</button></div>}
    {action && <UserAccessDialog action={action} onClose={() => setAction(undefined)} onSaved={() => setSaved(true)} />}
  </section>
  <StaffInvitations warehouses={warehouses.data?.warehouses} />
  </>;
}

function userIdentity(user: ManagedUser) {
  return <div className={styles.identity}>
    <ProfileAvatar name={user.name} />
    <div><strong><bdi>{user.name}</bdi></strong><small><bdi>{user.phone}</bdi></small>
      {user.role !== 'worker' && (user.suggestedSignInEmail || user.signInEmail) &&
        <small><bdi>{user.suggestedSignInEmail || user.signInEmail}</bdi></small>}</div>
  </div>;
}

function userStatus(active: boolean, t: ReturnType<typeof useTranslation>['t']) {
  return <span className={styles.status} data-active={active}>{t(active ? 'active' : 'inactive')}</span>;
}

function userMenu(user: ManagedUser, currentUserId: string | undefined, open: (action: UserAction) => void,
  t: ReturnType<typeof useTranslation>['t']) {
  const self = user.id === currentUserId && user.active;
  return <RowMenu id={'user-actions-' + user.id} label={t('recordActions', { name: user.name })}>
    <DropdownMenu.Item className="menu-item" onSelect={() => open({ mode: 'edit', user })}>
      <Pencil size={16} aria-hidden="true" />{t('editUser')}
    </DropdownMenu.Item>
    <DropdownMenu.Item className="menu-item" onSelect={() => open({ mode: 'reset', user })}>
      <KeyRound size={16} aria-hidden="true" />{t('resetPassword')}
    </DropdownMenu.Item>
    <DropdownMenu.Separator />
    <DropdownMenu.Item className="menu-item" data-danger={user.active || undefined} disabled={self}
      title={self ? t('selfDisableNote') : undefined} onSelect={() => open({ mode: 'status', user })}>
      {user.active ? <UserRoundX size={16} aria-hidden="true" /> : <UserRoundCheck size={16} aria-hidden="true" />}
      {t(user.active ? 'disableUser' : 'reactivateUser')}
    </DropdownMenu.Item>
  </RowMenu>;
}
