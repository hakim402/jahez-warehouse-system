import { useRef, useState, type FormEvent } from 'react';
import { Eye, EyeOff } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { Navigate, useLocation } from 'react-router';
import { isReceivingPath } from '../../../receiving/reviews/review-paths';
import { catalogSections } from '../../../catalog/catalog-sections';
import { ApiError } from '../../../../api/client';
import { OfficeAccessError, signIn, useSession } from '../../../../app/session';
import wordmark from '../../../../assets/jahez-wordmark.png';
import { LabeledField } from '../../../../shared/ui/LabeledField';
import { LanguageMenu } from '../../../../shared/ui/LanguageMenu';
import styles from './SignInPage.module.css';

type SignInError = 'invalidLogin' | 'officeAccess' | 'unavailableLogin';

export function SignInPage() {
  const { t } = useTranslation();
  const { session, restoring } = useSession();
  const identifierInput = useRef<HTMLInputElement>(null);
  const passwordInput = useRef<HTMLInputElement>(null);
  const [showPassword, setShowPassword] = useState(false);
  const [pending, setPending] = useState(false);
  const [missing, setMissing] = useState({ identifier: false, password: false });
  const [error, setError] = useState<SignInError>();

  const { state } = useLocation();
  if (restoring) return <main className="session-status" role="status">{t('loadingSession')}</main>;
  if (session) {
    const catalog = catalogSections.find(section => section.to === state?.catalogPath);
    if (catalog || state?.catalogPath === '/catalog') return <Navigate to={catalog?.to ?? catalogSections[0].to} replace />;
    const back = state?.receivingReturn;
    if (typeof back?.pathname === 'string' && isReceivingPath(back.pathname)) {
      return <Navigate to={{
        pathname: back.pathname, search: typeof back.search === 'string' ? back.search : '',
        hash: typeof back.hash === 'string' ? back.hash : '',
      }} replace />;
    }
    const inbox = typeof state?.inboxSearch === 'string' && /^\?notification=[0-9a-f-]+$/i.test(state.inboxSearch);
    return <Navigate to={inbox ? '/inbox' + state.inboxSearch : '/'} replace />;
  }

  function clearFieldError(field: keyof typeof missing) {
    if (missing[field]) setMissing((current) => ({ ...current, [field]: false }));
    if (error) setError(undefined);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (pending) return;

    const identifier = identifierInput.current?.value.trim() ?? '';
    const password = passwordInput.current?.value ?? '';
    setMissing({ identifier: !identifier, password: !password });
    setError(undefined);
    if (!identifier || !password) {
      (identifier ? passwordInput : identifierInput).current?.focus();
      return;
    }

    setPending(true);
    try {
      await signIn(identifier, password);
    } catch (failure) {
      if (failure instanceof OfficeAccessError) setError('officeAccess');
      else if (failure instanceof ApiError && failure.status === 401) setError('invalidLogin');
      else setError('unavailableLogin');
    } finally {
      setPending(false);
    }
  }

  const VisibilityIcon = showPassword ? EyeOff : Eye;

  return (
    <main className={styles.page + ' office-background'}>
      <div className={styles.language}><LanguageMenu showIcon={false} /></div>
      <section className={styles.card + ' surface'} aria-labelledby="sign-in-title">
        <header className={styles.heading}>
          <img src={wordmark} className={styles.logo} alt={t('office')} width="110" height="105" />
          <h1 id="sign-in-title">{t('signIn')}</h1>
          <p>{t('signInHelp')}</p>
        </header>
        <form className={styles.form} onSubmit={submit} noValidate aria-busy={pending}>
          <LabeledField label={t('signInIdentifier')} placeholder={t('signInIdentifier')} error={missing.identifier ? t('signInIdentifierRequired') : undefined}>
            {attributes => <input {...attributes} ref={identifierInput} name="identifier" type="text"
              dir="ltr" autoComplete="username" autoCapitalize="none" spellCheck={false} required onChange={() => clearFieldError('identifier')} />}
          </LabeledField>
          <LabeledField label={t('password')} placeholder={t('passwordPlaceholder')}
            error={missing.password ? t('passwordRequired') : undefined}>
            {attributes => <div className={styles.password}>
              <input {...attributes} ref={passwordInput} name="password" type={showPassword ? 'text' : 'password'}
                autoComplete="current-password" required onChange={() => clearFieldError('password')} />
              <button type="button" className={styles.visibility + ' icon-button'}
                aria-label={showPassword ? t('hidePassword') : t('showPassword')}
                onClick={() => setShowPassword((visible) => !visible)}>
                <VisibilityIcon size={19} aria-hidden="true" />
              </button>
            </div>}
          </LabeledField>
          {error && <p className="field-error" role="alert">{t(error)}</p>}
          <button type="submit" className="button button-primary" disabled={pending}>
            {t(pending ? 'signingIn' : 'signIn')}
          </button>
        </form>
      </section>
    </main>
  );
}
