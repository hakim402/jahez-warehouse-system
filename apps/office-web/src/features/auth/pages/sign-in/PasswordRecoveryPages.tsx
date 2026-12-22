import { useEffect, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { Link, useLocation, useNavigate } from 'react-router';
import { requestPasswordRecovery, resetOfficePassword } from '../../../../api/auth';
import { refreshCurrentSession } from '../../../../app/session';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { NewPasswordFields, passwordError } from '../../password-fields';
import { SignInCard } from './SignInCard';
import styles from './SignInPage.module.css';

export function ForgotPasswordPage() {
  const { t } = useTranslation();
  const [status, setStatus] = useState<'editing' | 'sending' | 'accepted' | 'failed'>('editing');

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (status === 'sending') return;
    const email = new FormData(event.currentTarget).get('email');
    if (typeof email !== 'string') return;
    setStatus('sending');
    try {
      await requestPasswordRecovery(email.trim());
      setStatus('accepted');
    } catch {
      setStatus('failed');
    }
  }

  return <SignInCard title={t('forgotPasswordTitle')} help={status === 'accepted' ? undefined : t('passwordRecoveryHelp')}>
    {status === 'accepted' ? <div className={styles.form}>
      <p role="status">{t('passwordRecoveryAccepted')}</p>
      <Link className="button button-primary" to="/sign-in">{t('backToSignIn')}</Link>
    </div> : <form className={styles.form} onSubmit={submit} aria-busy={status === 'sending'}>
      <LabeledField label={t('signInEmail')}>
        {attributes => <input {...attributes} type="email" name="email" autoComplete="email" dir="ltr"
          required maxLength={254} disabled={status === 'sending'} />}
      </LabeledField>
      {status === 'failed' && <p className="field-error" role="alert">{t('passwordRecoveryFailed')}</p>}
      <button className="button button-primary" type="submit" disabled={status === 'sending'}>
        {t(status === 'sending' ? 'sendingPasswordReset' : 'sendPasswordReset')}
      </button>
      <Link to="/sign-in" className={styles.secondaryLink}>{t('backToSignIn')}</Link>
    </form>}
  </SignInCard>;
}

export function ResetPasswordPage() {
  const { t } = useTranslation();
  const location = useLocation();
  const navigate = useNavigate();
  const [token, setToken] = useState(() => new URLSearchParams(location.hash.slice(1)).get('token'));
  const [pending, setPending] = useState(false);
  const [success, setSuccess] = useState(false);
  const [mismatch, setMismatch] = useState(false);
  const [error, setError] = useState<string>();

  useEffect(() => {
    if (location.hash) void navigate({ pathname: location.pathname }, { replace: true });
  }, [location.hash, location.pathname, navigate]);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!token || pending) return;
    const form = new FormData(event.currentTarget);
    const newPassword = form.get('newPassword');
    if (typeof newPassword !== 'string') return;
    if (newPassword !== form.get('confirmPassword')) {
      setMismatch(true);
      return;
    }
    setPending(true);
    setError(undefined);
    try {
      await resetOfficePassword(token, newPassword);
      await refreshCurrentSession();
      setToken(null);
      setSuccess(true);
    } catch (failure) {
      const message = passwordError(failure);
      if (message === 'passwordResetLinkInvalid') setToken(null);
      setError(message);
    } finally {
      setPending(false);
    }
  }

  return <SignInCard title={t(success ? 'passwordResetComplete' : 'resetPasswordTitle')}>
    {success ? <div className={styles.form}>
      <p role="status">{t('passwordResetSignIn')}</p>
      <Link className="button button-primary" to="/sign-in">{t('backToSignIn')}</Link>
    </div> : !token || !/^[a-zA-Z0-9_-]{43}$/.test(token) ? <div className={styles.form}>
      <p role="alert">{t('passwordResetLinkInvalid')}</p>
      <Link className="button button-primary" to="/forgot-password">{t('requestNewPasswordLink')}</Link>
      <Link className={styles.secondaryLink} to="/sign-in">{t('backToSignIn')}</Link>
    </div> : <form className={styles.form} onSubmit={submit} aria-busy={pending}>
      <NewPasswordFields disabled={pending} mismatch={mismatch} onEdit={() => { setMismatch(false); setError(undefined); }} />
      {error && <p className="field-error" role="alert">{t(error)}</p>}
      <button className="button button-primary" type="submit" disabled={pending}>{t(pending ? 'saving' : 'resetPasswordTitle')}</button>
    </form>}
  </SignInCard>;
}
