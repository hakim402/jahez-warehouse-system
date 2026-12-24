import { useEffect, useRef, useState, type FormEvent } from 'react';
import { ArrowRight, Eye, EyeOff, LockKeyhole, UserRound } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Link, Navigate, useLocation } from 'react-router';
import type { MfaChallenge } from '../../../../api/auth';
import { ApiError } from '../../../../api/client';
import { useWorkspace } from '../../../../app/workspace-preferences';
import { workspaceReturn } from '../../../../app/workspace-routes';
import { OfficeAccessError, signIn, useSession } from '../../../../app/session';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { MfaSignInForm } from './MfaSignInForm';
import { SignInCard } from './SignInCard';
import styles from './SignInPage.module.css';

type SignInError = 'invalidLogin' | 'officeAccess' | 'unavailableLogin' | 'mfaRateLimited' | 'mfaUnavailable';

export function SignInPage() {
  const { t } = useTranslation();
  const { session, restoring } = useSession();
  const workspace = useWorkspace();
  const identifierInput = useRef<HTMLInputElement>(null);
  const passwordInput = useRef<HTMLInputElement>(null);
  const [showPassword, setShowPassword] = useState(false);
  const [pending, setPending] = useState(false);
  const [missing, setMissing] = useState({ identifier: false, password: false });
  const [error, setError] = useState<SignInError>();
  const [challenge, setChallenge] = useState<MfaChallenge>();
  const [retryAt, setRetryAt] = useState(0);
  const [now, setNow] = useState(Date.now);
  const retrySeconds = Math.max(0, Math.ceil((retryAt - now) / 1000));
  useEffect(() => {
    if (!retrySeconds) return;
    const timer = window.setTimeout(() => setNow(Date.now()), 1000);
    return () => window.clearTimeout(timer);
  }, [retrySeconds, now]);

  const { state } = useLocation();
  if (restoring || session && workspace.isPending) return <main className="session-status" role="status">{t('loadingSession')}</main>;
  if (session) {
    const target = workspaceReturn(state?.returnTo, session.user.role === 'owner', workspace.data);
    return <Navigate to={target.to} replace state={target.warehouseId ? { workspaceWarehouseId: target.warehouseId } : null} />;
  }

  function clearFieldError(field: keyof typeof missing) {
    if (missing[field]) setMissing((current) => ({ ...current, [field]: false }));
    if (error) setError(undefined);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (pending || Date.now() < retryAt) return;

    const identifier = identifierInput.current?.value.trim() ?? '';
    const password = passwordInput.current?.value ?? '';
    setMissing({ identifier: !identifier, password: !password });
    setError(undefined);
    if (!identifier || !password) {
      (identifier ? passwordInput : identifierInput).current?.focus();
      return;
    }

    setPending(true);
    setShowPassword(false);
    try {
      setChallenge(await signIn(identifier, password) || undefined);
    } catch (failure) {
      if (failure instanceof OfficeAccessError) setError('officeAccess');
      else if (failure instanceof ApiError && failure.status === 401) setError('invalidLogin');
      else if (failure instanceof ApiError && failure.details.code === 'MFA_RATE_LIMITED') setError('mfaRateLimited');
      else if (failure instanceof ApiError && failure.details.code === 'MFA_UNAVAILABLE') setError('mfaUnavailable');
      else if (failure instanceof ApiError && failure.status === 429) {
        const at = Date.now();
        const supplied = failure.details.retryAfter;
        setNow(at);
        setRetryAt(at + (typeof supplied === 'number' && Number.isFinite(supplied) ? Math.max(1, supplied) : 60) * 1000);
      }
      else setError('unavailableLogin');
    } finally {
      setPending(false);
    }
  }

  const VisibilityIcon = showPassword ? EyeOff : Eye;

  if (challenge) return <MfaSignInForm challenge={challenge} onBack={() => setChallenge(undefined)} />;

  return (
    <SignInCard title={t('signIn')} help={t('signInHelp')}>
      <form className={styles.form} onSubmit={submit} noValidate aria-busy={pending}>
        <LabeledField control="custom" label={t('signInIdentifier')} error={missing.identifier ? t('signInIdentifierRequired') : undefined}>
          {attributes => <div className={styles.inputWithIcon}>
            <UserRound size={17} aria-hidden="true" />
            <input {...attributes} ref={identifierInput} name="identifier" type="text" placeholder="office@example.com"
              dir="ltr" autoComplete="username" autoCapitalize="none" spellCheck={false} maxLength={254}
              required onChange={() => clearFieldError('identifier')} />
          </div>}
        </LabeledField>
        <LabeledField control="custom" label={t('password')}
          error={missing.password ? t('passwordRequired') : undefined}>
          {attributes => <div className={styles.inputWithIcon + ' ' + styles.password}>
            <LockKeyhole size={17} aria-hidden="true" />
            <input {...attributes} ref={passwordInput} name="password" type={showPassword ? 'text' : 'password'}
              placeholder={t('passwordPlaceholder')} autoComplete="current-password" required onChange={() => clearFieldError('password')} />
            <button type="button" className={styles.visibility + ' icon-button'}
              aria-label={showPassword ? t('hidePassword') : t('showPassword')}
              onClick={() => setShowPassword((visible) => !visible)}>
              <VisibilityIcon size={19} aria-hidden="true" />
            </button>
          </div>}
        </LabeledField>
        {error && <p className="field-error" role="alert">{t(error)}</p>}
        {retrySeconds > 0 && <p className={styles.retryMessage}>{t('signInRateLimited', { seconds: retrySeconds })}</p>}
        <button type="submit" className="button button-primary" disabled={pending || retrySeconds > 0}>
          {t(pending ? 'signingIn' : 'signIn')}<ArrowRight size={16} className="rtl-icon" aria-hidden="true" />
        </button>
        <Link className={styles.secondaryLink} to="/forgot-password">{t('forgotPassword')}</Link>
      </form>
    </SignInCard>
  );
}
