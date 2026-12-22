import { useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { Link } from 'react-router';
import { ApiError, requestJson } from '../../../../api/client';
import { signOut, useSession } from '../../../../app/session';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { NewPasswordFields } from '../../password-fields';
import { SignInCard } from './SignInCard';
import { useEmailLinkToken } from './use-email-link-token';
import styles from './SignInPage.module.css';

export function AcceptInvitationPage() {
  const { t } = useTranslation();
  const { session } = useSession();
  const [token, clearToken] = useEmailLinkToken();
  const [pending, setPending] = useState(false);
  const [role, setRole] = useState<'owner' | 'trader' | 'worker'>();
  const [mismatch, setMismatch] = useState(false);
  const [error, setError] = useState<string>();

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!token || pending) return;
    const form = new FormData(event.currentTarget);
    const name = String(form.get('name') ?? '').trim();
    const password = form.get('newPassword');
    if (password !== form.get('confirmPassword')) { setMismatch(true); return; }
    if (!name) { setError('requiredValue'); return; }
    setPending(true);
    setError(undefined);
    try {
      const result = await requestJson<{ role: 'owner' | 'trader' | 'worker' }>('/auth/invitations/accept', {
        method: 'POST', json: { token, name, password },
      });
      setRole(result.role);
      clearToken();
    } catch (failure) {
      const code = failure instanceof ApiError ? failure.details.code : undefined;
      if (code === 'INVITATION_INVALID') clearToken();
      setError(code === 'INVITATION_ACCOUNT_CONFLICT' ? 'invitationAccountConflict' :
        code === 'PASSWORD_LENGTH' ? 'passwordLengthHint' : 'invitationFailed');
    } finally { setPending(false); }
  }

  return <SignInCard title={t(role ? 'invitationAcceptedTitle' : 'acceptInvitation')}>
    {role ? <div className={styles.form}>
      <p role="status">{t(role === 'worker' ? 'invitationWorkerNext' : 'invitationOfficeNext')}</p>
      {role !== 'worker' && <Link className="button button-primary" to="/sign-in" onClick={session ? () => void signOut() : undefined}>
        {t(session ? 'invitationSwitchAccount' : 'signIn')}
      </Link>}
    </div> : !token ? <div className={styles.form}>
      <p role="alert">{t('invitationLinkInvalid')}</p>
      <Link className={styles.secondaryLink} to="/sign-in">{t('backToSignIn')}</Link>
    </div> : <form className={styles.form} onSubmit={submit} aria-busy={pending}>
      <LabeledField label={t('profileDisplayName')}>
        {props => <input {...props} name="name" autoComplete="name" required maxLength={200} disabled={pending} />}
      </LabeledField>
      <NewPasswordFields disabled={pending} mismatch={mismatch} onEdit={() => { setMismatch(false); setError(undefined); }} />
      {error && <p className="field-error" role="alert">{t(error)}</p>}
      <button type="submit" className="button button-primary" disabled={pending}>{t(pending ? 'saving' : 'acceptInvitation')}</button>
    </form>}
  </SignInCard>;
}
