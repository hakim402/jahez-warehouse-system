import { Eye, EyeOff, KeyRound, Mail, Pencil, Phone, ShieldCheck, UserRound, UserRoundCheck, UserRoundPlus, UserRoundX } from 'lucide-react';
import { useState, type FormEvent } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useTranslation } from 'react-i18next';
import { refreshCurrentSession, signOut, useSession } from '../../../app/session';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { ProfileAvatar } from '../../auth/ProfileAvatar';
import { WarehouseAssignmentFields } from './WarehouseAssignmentFields';
import { UserRoleField } from './UserRoleField';
import { getManagedUser, resetManagedPassword, saveManagedUser, useAssignmentWarehouses, useSettingsKeys, type ManagedRole, type ManagedUser } from '../settings-api';
import { settingsFailure } from '../settings-error';
import styles from './AccessSettings.module.css';
import settingsStyles from './SettingsPage.module.css';

export type UserAction = { mode: 'create' } | { mode: 'edit' | 'reset' | 'status'; user: ManagedUser };
export function UserAccessDialog({ action, onClose, onSaved }: { action: UserAction; onClose: () => void; onSaved: () => void }) {
  const { t } = useTranslation();
  const { session } = useSession();
  const cache = useQueryClient();
  const keys = useSettingsKeys();
  const warehouses = useAssignmentWarehouses();
  const initial = action.mode === 'create' ? undefined : action.user;
  const [user, setUser] = useState(initial);
  const [name, setName] = useState(initial?.name ?? '');
  const [phone, setPhone] = useState(initial?.phone ?? '');
  const [email, setEmail] = useState(initial?.workerSignInEmail ?? initial?.suggestedSignInEmail ?? initial?.signInEmail ?? '');
  const [role, setRole] = useState<ManagedRole>(initial?.role ?? 'worker');
  const [ids, setIds] = useState(initial?.warehouseIds ?? []);
  const [password, setPassword] = useState('');
  const [repeat, setRepeat] = useState('');
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [failure, setFailure] = useState<ReturnType<typeof settingsFailure>>();
  const [busy, setBusy] = useState(false);
  const identity = action.mode === 'create' || action.mode === 'edit';
  const needsPassword = action.mode === 'create' || action.mode === 'reset';
  const disabling = action.mode === 'status' && user?.active;
  const icon = action.mode === 'create' ? UserRoundPlus : action.mode === 'edit' ? Pencil :
    action.mode === 'reset' ? KeyRound : disabling ? UserRoundX : UserRoundCheck;
  const title = action.mode === 'create' ? 'addUser' : action.mode === 'edit' ? 'editUser' : action.mode === 'reset' ? 'resetPassword' : user?.active ? 'disableUser' : 'reactivateUser';
  const submitLabel = action.mode === 'create' ? 'createUser' : action.mode === 'edit' ? 'staffSave' : title;

  async function reload() {
    if (!user || busy) return;
    setBusy(true);
    try {
      const latest = await getManagedUser(user.id);
      setUser(latest); setName(latest.name); setPhone(latest.phone); setRole(latest.role); setIds(latest.warehouseIds);
      setEmail(latest.workerSignInEmail ?? latest.suggestedSignInEmail ?? latest.signInEmail ?? '');
      setPassword(''); setRepeat(''); setErrors({}); setFailure(undefined);
      await warehouses.refetch();
    } catch (error) { setFailure(settingsFailure(error, t)); }
    finally { setBusy(false); }
  }
  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const invalid: Record<string, string> = {};
    if (identity && !name.trim()) invalid.name = t('requiredValue');
    if (identity && !phone.trim()) invalid.phone = t('requiredValue');
    const emailInput = event.currentTarget.elements.namedItem('suggestedSignInEmail');
    if (emailInput instanceof HTMLInputElement && !emailInput.validity.valid) invalid.email = t('managedSignInEmailInvalid');
    if (needsPassword && (password.length < 12 || password.length > 128)) invalid.password = t('passwordLength');
    if (action.mode === 'reset' && repeat !== password) invalid.repeat = t('passwordMismatch');
    setErrors(invalid);
    if (Object.keys(invalid).length) { requestAnimationFrame(() => document.querySelector<HTMLElement>('.office-dialog [aria-invalid="true"]')?.focus()); return; }
    if (identity && !warehouses.data) return;
    setBusy(true); setFailure(undefined);
    try {
      const result = action.mode === 'reset'
        ? await resetManagedPassword(user!.id, password, user!.version)
        : await saveManagedUser(action.mode === 'status' ? { active: !user!.active, expectedVersion: user!.version } : {
          name: name.trim(), phone: phone.trim(), role, warehouseIds: ids,
          suggestedSignInEmail: email.trim() || null,
          ...(user ? { expectedVersion: user.version } : { initialPassword: password }),
        }, user?.id);
      if (result.user.id === session?.user.id) {
        if (result.sessionsRevoked) { await signOut(); return; }
        await refreshCurrentSession();
      }
      await Promise.all([keys.users, keys.warehouses, keys.tolerances, ['warehouse'], ['sessions']].map(queryKey => cache.invalidateQueries({ queryKey })));
      onSaved(); onClose();
    } catch (error) { setFailure(settingsFailure(error, t)); }
    finally { setBusy(false); }
  }
  return <OfficeDialog title={t(title)} icon={icon} className={settingsStyles.securityDialog}
    onClose={onClose} busy={busy} returnFocus={() =>
    action.mode === 'create' ? document.querySelector('button[data-user-action="create"]') :
      document.getElementById('user-actions-' + initial?.id)}>
    <form onSubmit={save} noValidate><fieldset className={'office-dialog-body ' + styles.fields} disabled={busy}>
      {user && !identity && <div className={styles.accountSummary}>
        <ProfileAvatar name={user.name} />
        <div><strong><bdi>{user.name}</bdi></strong>
          <p className="secondary-line">{t(user.role)} · <bdi>{user.phone}</bdi></p>
        </div>
      </div>}
      {identity && <div className={styles.twoColumns}>
        <LabeledField label={t('name')} icon={UserRound} error={errors.name}>
          {props => <input {...props} autoComplete="off" maxLength={200} value={name} onChange={event => setName(event.target.value)} />}
        </LabeledField>
        <LabeledField label={t('phone')} icon={Phone} error={errors.phone}>
          {props => <input {...props} type="tel" dir="ltr" autoComplete="off" maxLength={64} value={phone} onChange={event => setPhone(event.target.value)} />}
        </LabeledField>
      </div>}
      {identity && <UserRoleField role={role} onChange={setRole} disabled={busy} />}
      {identity && <LabeledField label={t('signInEmail')} icon={Mail}
        hint={t(role === 'worker' ? 'managedWorkerSignInEmailHint' : 'managedSignInEmailHint')} error={errors.email}>
        {props => <input {...props} name="suggestedSignInEmail" type="email" dir="ltr" maxLength={254}
          value={email} onChange={event => setEmail(event.target.value)} />}
      </LabeledField>}
      {identity && user?.signInEmail && <p className="muted-text">
        {t('verifiedEmail')} · <bdi>{user.signInEmail}</bdi>
      </p>}
      {needsPassword && <ManagedPasswordField key={'password-' + user?.version} label={t(action.mode === 'create' ? 'initialPassword' : 'newPassword')}
        error={errors.password} hint={t('passwordRules')} value={password} onChange={setPassword} />}
      {action.mode === 'reset' && <ManagedPasswordField key={'repeat-' + user?.version} label={t('repeatPassword')}
        error={errors.repeat} value={repeat} onChange={setRepeat} confirm />}
      {identity && <QueryState query={warehouses}>
        <WarehouseAssignmentFields warehouses={warehouses.data?.warehouses ?? []} ids={ids} onChange={setIds} />
      </QueryState>}
      {action.mode !== 'create' && <p className={styles.note}>{t(action.mode === 'reset' ? 'resetSessionNote' :
        action.mode === 'status' ? disabling ? 'disableNote' : 'reactivateNote' : 'permissionSessionNote')}</p>}
      {failure && <div role="alert" className={styles.failure}><p>{failure.message}</p>{failure.stale && <button type="button" className="button" onClick={() => void reload()}>{t('reloadLatest')}</button>}{!failure.stale && identity && <button type="button" className="button" onClick={() => void warehouses.refetch()}>{t('retry')}</button>}</div>}
    </fieldset><div className="office-dialog-actions">
      <button type="button" className="button" disabled={busy} onClick={onClose}>{t('cancel')}</button>
      <button type="submit" className={'button ' + (disabling ? 'button-danger' : 'button-primary')}
        disabled={busy || Boolean(failure?.stale) || (identity && (!warehouses.data || warehouses.isError))}>
        {t(busy ? 'saving' : submitLabel)}
      </button>
    </div></form>
  </OfficeDialog>;
}

function ManagedPasswordField({ label, value, onChange, error, hint, confirm = false }: {
  label: string; value: string; onChange: (value: string) => void; error?: string; hint?: string; confirm?: boolean;
}) {
  const { t } = useTranslation();
  const [visible, setVisible] = useState(false);
  const Icon = visible ? EyeOff : Eye;
  return <div className={styles.passwordField}>
    <LabeledField label={label} icon={confirm ? ShieldCheck : KeyRound} error={error} hint={hint}>
      {props => <>
        <input {...props} type={visible ? 'text' : 'password'} autoComplete="new-password" autoCapitalize="none"
          autoCorrect="off" spellCheck={false} maxLength={128}
          minLength={confirm ? undefined : 12} value={value} onChange={event => onChange(event.target.value)} />
        <button type="button" className={'icon-button ' + styles.passwordToggle} aria-controls={props.id}
          aria-label={t(visible ? 'hidePassword' : 'showPassword')} onClick={() => setVisible(current => !current)}>
          <Icon size={16} aria-hidden="true" />
        </button>
      </>}
    </LabeledField>
  </div>;
}
