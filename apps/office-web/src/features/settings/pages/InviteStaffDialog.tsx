import { Mail, MailPlus, Phone } from 'lucide-react';
import { useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { useWorkspace } from '../../../app/workspace-preferences';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { QueryState } from '../../../shared/ui/QueryState';
import { invitationError, inviteStaff, type Invitation } from '../invitations-api';
import type { ManagedRole } from '../settings-api';
import { WarehouseAssignmentFields } from './WarehouseAssignmentFields';
import { UserRoleField } from './UserRoleField';
import styles from './AccessSettings.module.css';
import settingsStyles from './SettingsPage.module.css';

export function InviteStaffDialog({ onClose, onSaved }: {
  onClose: () => void;
  onSaved: (invitation: Invitation) => void;
}) {
  const { t } = useTranslation();
  const workspace = useWorkspace();
  const warehouses = workspace.data?.warehouses ?? [];
  const [role, setRole] = useState<ManagedRole>('trader');
  const [ids, setIds] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string>();
  const operation = useRef<{ signature: string; id: string }>(undefined);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (busy) return;
    const form = new FormData(event.currentTarget);
    const email = String(form.get('email') ?? '').trim();
    const phone = String(form.get('phone') ?? '').trim() || null;
    const body = { email, phone, role, warehouseIds: [...ids].sort() };
    const signature = JSON.stringify(body);
    if (operation.current?.signature !== signature) operation.current = { signature, id: crypto.randomUUID() };
    setBusy(true);
    setError(undefined);
    try {
      onSaved(await inviteStaff({ ...body, clientOperationId: operation.current.id }));
    } catch (failure) {
      setError(invitationError(failure));
    } finally { setBusy(false); }
  }

  return <OfficeDialog title={t('inviteStaff')} icon={MailPlus}
    className={settingsStyles.securityDialog + ' ' + styles.inviteDialog} onClose={onClose} busy={busy}>
    <form onSubmit={submit}>
      <div className="office-dialog-body">
        <fieldset className={styles.fields} disabled={busy}>
          <div className={styles.twoColumns}>
            <LabeledField label={t('invitationEmail')} icon={Mail}>
              {props => <input {...props} name="email" type="email" dir="ltr" required maxLength={254} />}
            </LabeledField>
            <LabeledField label={t('invitationPhone')} icon={Phone} hint={t('invitationPhoneHint')}>
              {props => <input {...props} name="phone" type="tel" dir="ltr" maxLength={16} />}
            </LabeledField>
          </div>
          <UserRoleField role={role} onChange={setRole} disabled={busy} />
          <QueryState query={workspace}>
            <WarehouseAssignmentFields warehouses={warehouses} ids={ids} onChange={setIds} />
          </QueryState>
          {error && <p className="field-error" role="alert">{t(error)}</p>}
        </fieldset>
      </div>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={busy} onClick={onClose}>{t('cancel')}</button>
        <button type="submit" className="button button-primary"
          disabled={busy || !ids.length || workspace.isError || !ids.every(id => warehouses.some(warehouse => warehouse.id === id))}>
          {t(busy ? 'saving' : 'sendInvitation')}
        </button>
      </div>
    </form>
  </OfficeDialog>;
}
