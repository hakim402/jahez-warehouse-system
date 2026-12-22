import { KeyRound, LockKeyhole } from 'lucide-react';
import { useId, useRef, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { authenticatedJson, currentSessionId, signOut } from '../../../app/session';
import { LabeledField } from '../../../shared/ui/LabeledField';
import { OfficeDialog } from '../../../shared/ui/OfficeDialog';
import { NewPasswordFields, passwordError } from '../../auth/password-fields';
import { AccountSecurityRow } from './AccountSecurityRow';
import styles from './SettingsPage.module.css';

export function ChangePasswordSettings() {
  const { t } = useTranslation();
  const formId = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [pending, setPending] = useState(false);
  const [mismatch, setMismatch] = useState(false);
  const [error, setError] = useState<string>();

  function clearErrors() {
    setMismatch(false);
    setError(undefined);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (pending) return;
    const form = new FormData(event.currentTarget);
    const currentPassword = form.get('currentPassword');
    const newPassword = form.get('newPassword');
    if (newPassword !== form.get('confirmPassword')) {
      setMismatch(true);
      return;
    }
    const sessionId = currentSessionId();
    setPending(true);
    setError(undefined);
    try {
      await authenticatedJson('/auth/password/change', { method: 'POST', json: { currentPassword, newPassword } });
      if (sessionId && sessionId === currentSessionId()) await signOut();
    } catch (failure) {
      setError(passwordError(failure));
    } finally {
      setPending(false);
    }
  }

  return <>
    <AccountSecurityRow icon={KeyRound} title={t('password')} actionLabel={t('changePassword')}
      buttonRef={trigger} onClick={() => { clearErrors(); setOpen(true); }} />
    {open && <OfficeDialog title={t('changePassword')} icon={KeyRound} className={styles.securityDialog} busy={pending}
      onClose={() => setOpen(false)} returnFocus={() => trigger.current}>
      <form className="office-dialog-body" id={formId} onSubmit={submit} aria-busy={pending}>
        <p className={styles.dialogNote}>{t('passwordChangeSignOut')}</p>
        <LabeledField label={t('currentAccountPassword')} icon={LockKeyhole}>
          {attributes => <input {...attributes} name="currentPassword" type="password" autoComplete="current-password"
            maxLength={128} required disabled={pending} onChange={clearErrors} />}
        </LabeledField>
        <NewPasswordFields disabled={pending} mismatch={mismatch} onEdit={clearErrors} withIcons />
        {error && <p className="field-error" role="alert">{t(error)}</p>}
      </form>
      <div className="office-dialog-actions">
        <button type="button" className="button" disabled={pending} onClick={() => setOpen(false)}>{t('cancel')}</button>
        <button type="submit" form={formId} className="button button-primary" disabled={pending}>
          {t(pending ? 'saving' : 'changePassword')}
        </button>
      </div>
    </OfficeDialog>}
  </>;
}
